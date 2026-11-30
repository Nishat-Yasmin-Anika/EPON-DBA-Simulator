#!/usr/bin/env python3
"""
EPON DBA Full Independent Verification Script
=============================================

Purpose
-------
This script is an external Python verification companion for a MATLAB thesis
simulator of fixed-cycle EPON upstream Dynamic Bandwidth Allocation (DBA).
It is designed for defense use, not to replace the MATLAB thesis simulator.

It verifies four things:
  1. The analytical service-cap threshold for heavy ONU instability.
  2. The queue/delay behavior of fixed-cycle DBA schemes under symmetric and
     asymmetric traffic.
  3. Robustness under asymmetry sweep, cycle-time sensitivity, bursty traffic,
     and critical seed extension.
  4. Optional ML-ready trace export for future ML/DL DBA prediction work.

Main thesis defense angle
-------------------------
The key separable result is not "a new redistribution algorithm". The key result
is service-cap instability diagnosis:

    fixed/limited capped service fails for heavy ONUs when
    lambda_heavy > service_cap.

With the default EPON parameters:
    W_max = 120 us
    packet_time = 12.576 us
    service_cap = floor(120 / 12.576) = 9 packets/cycle
    lambda_heavy ~= 19.08 * rho packets/cycle
    threshold rho ~= 9 / 19.08 ~= 0.47

Outputs
-------
Default output folder: py_verification/
  summary_results_python.csv
  theory_threshold.csv
  stability_map.csv
  per_onu_summary.csv
  sanity_report.txt
  figures/*.png
  optional: ml_ready_traces.csv.gz

Example commands
----------------
Quick smoke test:
  python epon_full_verification.py --profile quick

Defense run:
  python epon_full_verification.py --profile defense --export-ml

Full run:
  python epon_full_verification.py --profile full --export-ml

Compare to MATLAB CSV, if available:
  python epon_full_verification.py --profile defense --matlab-csv results/summary_results.csv

Author note
-----------
Keep this script as "independent Python verification" in defense. Do not claim
that it is the main thesis simulator if the main work is MATLAB.
"""

from __future__ import annotations

import argparse
import gzip
import math
import os
from collections import defaultdict, deque
from dataclasses import dataclass, replace
from pathlib import Path
from typing import Deque, Dict, Iterable, List, Optional, Tuple

import numpy as np
import pandas as pd

try:
    import matplotlib.pyplot as plt
except Exception:  # pragma: no cover
    plt = None


# ---------------------------------------------------------------------------
# Parameters
# ---------------------------------------------------------------------------

@dataclass(frozen=True)
class EPONParams:
    # EPON model
    n_onu: int = 16
    t_cycle_us: float = 2000.0
    data_fraction: float = 0.96       # 1920 us data part for 2000 us cycle
    packet_time_us: float = 12.576
    w_max_us: float = 120.0
    rtt_us: float = 196.0

    # Simulation control
    num_cycles: int = 5000
    warmup_cycles: int = 500
    seeds: Tuple[int, ...] = (1, 2, 3, 4, 5)
    load_values: Tuple[float, ...] = tuple(np.round(np.arange(0.1, 1.0, 0.1), 2))

    # Traffic pattern
    heavy_count: int = 4
    medium_count: int = 4
    light_count: int = 8
    baseline_heavy_weight: float = 4.0
    baseline_medium_weight: float = 2.0
    baseline_light_weight: float = 1.0

    # Bursty traffic options
    burst_on_probability: float = 0.20
    burst_factor: float = 4.0
    burst_p_on_to_off: float = 0.10
    burst_p_off_to_on: float = 0.025

    # Stability flag
    unstable_slope_packets_per_cycle: float = 0.025
    unstable_final_queue_packets: int = 250

    # Output
    output_dir: str = "py_verification"

    @property
    def data_time_us(self) -> float:
        return self.t_cycle_us * self.data_fraction

    @property
    def packet_capacity_float(self) -> float:
        return self.data_time_us / self.packet_time_us

    @property
    def packet_capacity_int(self) -> int:
        return int(math.floor(self.packet_capacity_float))

    @property
    def w_max_packets(self) -> int:
        return int(math.floor(self.w_max_us / self.packet_time_us))

    @property
    def delay_floor_us(self) -> float:
        return self.t_cycle_us + self.rtt_us


def params_for_profile(profile: str) -> EPONParams:
    """Return practical parameter sets for quick, defense, and full runs."""
    base = EPONParams()
    if profile == "quick":
        return replace(base, num_cycles=1200, warmup_cycles=200, seeds=(1, 2),
                       load_values=(0.1, 0.3, 0.47, 0.5, 0.7, 0.9),
                       output_dir="py_verification_quick")
    if profile == "defense":
        return base
    if profile == "full":
        return replace(base, num_cycles=10000, warmup_cycles=1000,
                       output_dir="py_verification_full")
    raise ValueError(f"Unknown profile: {profile}")


ALGORITHMS = (
    "fixed_equal",
    "limited",
    "demand_proportional",
    "excess_redistribution",
)

TRAFFIC_CASES = (
    "symmetric",
    "asymmetric",
)


# ---------------------------------------------------------------------------
# Utility functions
# ---------------------------------------------------------------------------

def ensure_dirs(out: Path) -> None:
    out.mkdir(parents=True, exist_ok=True)
    (out / "figures").mkdir(parents=True, exist_ok=True)


def onu_classes(p: EPONParams) -> List[str]:
    classes = ["heavy"] * p.heavy_count + ["medium"] * p.medium_count + ["light"] * p.light_count
    if len(classes) != p.n_onu:
        raise ValueError("heavy_count + medium_count + light_count must equal n_onu")
    return classes


def traffic_weights(p: EPONParams, traffic_case: str, heavy_weight: Optional[float] = None) -> np.ndarray:
    """Return per-ONU traffic shares that sum to 1."""
    if traffic_case == "symmetric":
        return np.ones(p.n_onu) / p.n_onu

    if traffic_case != "asymmetric":
        raise ValueError(f"Unknown traffic_case: {traffic_case}")

    h = p.baseline_heavy_weight if heavy_weight is None else float(heavy_weight)
    weights = (
        [h] * p.heavy_count
        + [p.baseline_medium_weight] * p.medium_count
        + [p.baseline_light_weight] * p.light_count
    )
    w = np.asarray(weights, dtype=float)
    return w / w.sum()


def offered_lambda_per_onu(
    p: EPONParams,
    rho: float,
    traffic_case: str,
    heavy_weight: Optional[float] = None,
) -> np.ndarray:
    """Mean packet arrivals per ONU per cycle."""
    total_mean = rho * p.packet_capacity_float
    return total_mean * traffic_weights(p, traffic_case, heavy_weight)


def largest_remainder_allocation(raw: np.ndarray, total: int, caps: Optional[np.ndarray] = None) -> np.ndarray:
    """Integer allocation using largest-remainder rounding with optional caps."""
    if total <= 0 or raw.sum() <= 0:
        return np.zeros_like(raw, dtype=int)

    raw = np.asarray(raw, dtype=float)
    if caps is None:
        caps = np.full(raw.shape, np.iinfo(np.int32).max, dtype=int)
    else:
        caps = np.asarray(caps, dtype=int)

    alloc = np.floor(raw).astype(int)
    alloc = np.minimum(alloc, caps)

    remaining = min(total, int(caps.sum())) - int(alloc.sum())
    if remaining <= 0:
        return alloc

    frac = raw - np.floor(raw)
    # Repeated loop handles rare cap collisions safely.
    while remaining > 0:
        eligible = np.where(alloc < caps)[0]
        if eligible.size == 0:
            break
        order = eligible[np.argsort(-frac[eligible])]
        changed = False
        for idx in order:
            if remaining <= 0:
                break
            if alloc[idx] < caps[idx]:
                alloc[idx] += 1
                remaining -= 1
                changed = True
        if not changed:
            break
        # After one pass, all fractional priorities were used. Continue with
        # same order if remaining allocation is still possible.
        frac = np.ones_like(frac)
    return alloc


def proportional_capped_integer(needs: np.ndarray, amount: int) -> np.ndarray:
    """Allocate integer amount proportionally without exceeding integer needs."""
    needs = np.asarray(needs, dtype=int)
    amount = min(int(amount), int(needs.sum()))
    if amount <= 0 or needs.sum() <= 0:
        return np.zeros_like(needs, dtype=int)
    raw = amount * needs / needs.sum()
    return largest_remainder_allocation(raw, amount, caps=needs)


def compute_grants(p: EPONParams, algorithm: str, reported_queue: np.ndarray) -> np.ndarray:
    """Compute packet grants from previous-cycle reported queue."""
    req = np.asarray(reported_queue, dtype=int)
    cap = p.packet_capacity_int
    wcap = p.w_max_packets

    if algorithm == "fixed_equal":
        # Fixed window is reserved even if queue is empty.
        grants = np.full(p.n_onu, wcap, dtype=int)
        # Guard against impossible parameter settings.
        if grants.sum() > cap:
            grants = largest_remainder_allocation(grants.astype(float), cap, caps=grants)
        return grants

    if algorithm == "limited":
        return np.minimum(req, wcap).astype(int)

    if algorithm == "demand_proportional":
        if req.sum() <= cap:
            return req.astype(int)
        raw = cap * req / req.sum()
        return largest_remainder_allocation(raw, cap, caps=req)

    if algorithm == "excess_redistribution":
        base = np.minimum(req, wcap).astype(int)
        residual = cap - int(base.sum())
        if residual <= 0:
            return base
        needs = np.maximum(req - base, 0)
        extra = proportional_capped_integer(needs, residual)
        return base + extra

    raise ValueError(f"Unknown algorithm: {algorithm}")


def percentile_from_hist(hist: Dict[int, int], percentile: float, p: EPONParams) -> float:
    """Percentile delay in ms from histogram keyed by delay cycles."""
    total = int(sum(hist.values()))
    if total <= 0:
        return float("nan")
    target = percentile / 100.0 * total
    running = 0
    for delay_cycles in sorted(hist):
        running += hist[delay_cycles]
        if running >= target:
            return (delay_cycles * p.t_cycle_us + p.rtt_us) / 1000.0
    last = max(hist)
    return (last * p.t_cycle_us + p.rtt_us) / 1000.0


def average_delay_from_hist(hist: Dict[int, int], p: EPONParams) -> float:
    total = int(sum(hist.values()))
    if total <= 0:
        return float("nan")
    total_us = sum((delay_cycles * p.t_cycle_us + p.rtt_us) * count for delay_cycles, count in hist.items())
    return (total_us / total) / 1000.0


def max_delay_from_hist(hist: Dict[int, int], p: EPONParams) -> float:
    if not hist:
        return float("nan")
    return (max(hist) * p.t_cycle_us + p.rtt_us) / 1000.0


def jain_fairness(x: np.ndarray) -> float:
    x = np.asarray(x, dtype=float)
    valid = np.isfinite(x)
    x = x[valid]
    if x.size == 0 or np.sum(x * x) == 0:
        return float("nan")
    return float((x.sum() ** 2) / (x.size * np.sum(x * x)))


def slope_per_cycle(series: List[int]) -> float:
    if len(series) < 2:
        return 0.0
    y = np.asarray(series, dtype=float)
    x = np.arange(len(y), dtype=float)
    x -= x.mean()
    denom = float(np.sum(x * x))
    if denom == 0:
        return 0.0
    return float(np.sum(x * (y - y.mean())) / denom)


# ---------------------------------------------------------------------------
# Simulation core
# ---------------------------------------------------------------------------

@dataclass
class SimulationResult:
    summary: Dict[str, float]
    per_onu: pd.DataFrame
    stability_samples: pd.DataFrame
    ml_trace: Optional[pd.DataFrame]
    sanity: Dict[str, object]


def run_one_simulation(
    p: EPONParams,
    algorithm: str,
    rho: float,
    traffic_case: str,
    seed: int,
    arrival_mode: str = "poisson",
    heavy_weight: Optional[float] = None,
    trace_ml: bool = False,
    trace_every: int = 1,
) -> SimulationResult:
    """Run one independent fixed-cycle EPON queue simulation."""
    rng = np.random.default_rng(seed)
    lambdas = offered_lambda_per_onu(p, rho, traffic_case, heavy_weight)
    classes = onu_classes(p)

    # Queue item: (arrival_cycle, packet_count, measured_flag)
    queues: List[Deque[Tuple[int, int, bool]]] = [deque() for _ in range(p.n_onu)]
    qlen = np.zeros(p.n_onu, dtype=int)
    reported_queue = np.zeros(p.n_onu, dtype=int)

    generated_measured = np.zeros(p.n_onu, dtype=np.int64)
    served_measured = np.zeros(p.n_onu, dtype=np.int64)
    served_capacity_after_warmup = 0
    generated_capacity_after_warmup = 0
    wasted_capacity_after_warmup = 0
    granted_after_warmup = 0

    delay_hist: Dict[int, int] = defaultdict(int)
    total_queue_series: List[int] = []
    heavy_queue_series: List[int] = []
    queue_samples = []
    ml_rows = []

    sanity = {
        "negative_queue_violations": 0,
        "capacity_violations": 0,
        "grant_capacity_violations": 0,
        "min_delay_cycle_seen": None,
        "max_queue_seen": 0,
    }

    # Bursty ON/OFF states, initialized at stationary probability.
    burst_state = rng.random(p.n_onu) < p.burst_on_probability
    p_on = p.burst_on_probability
    burst_off_factor = max((1.0 - p_on * p.burst_factor) / max(1.0 - p_on, 1e-9), 0.0)

    for cycle in range(p.num_cycles):
        q_before_grant = qlen.copy()
        grants = compute_grants(p, algorithm, reported_queue)

        if grants.sum() > p.packet_capacity_int:
            sanity["grant_capacity_violations"] += 1

        served_this_cycle = np.zeros(p.n_onu, dtype=int)
        served_measured_this_cycle = np.zeros(p.n_onu, dtype=int)

        # Serve packets according to grants.
        for onu in range(p.n_onu):
            to_serve = min(int(grants[onu]), int(qlen[onu]))
            served_this_cycle[onu] = to_serve
            qlen[onu] -= to_serve
            remaining = to_serve

            while remaining > 0:
                if not queues[onu]:
                    raise RuntimeError("Internal queue mismatch: qlen positive but deque empty")
                arr_cycle, count, measured = queues[onu][0]
                take = min(remaining, count)
                delay_cycles = cycle - arr_cycle
                if measured and cycle >= p.warmup_cycles:
                    delay_hist[delay_cycles] += take
                    served_measured[onu] += take
                    served_measured_this_cycle[onu] += take
                    if sanity["min_delay_cycle_seen"] is None:
                        sanity["min_delay_cycle_seen"] = delay_cycles
                    else:
                        sanity["min_delay_cycle_seen"] = min(sanity["min_delay_cycle_seen"], delay_cycles)
                count -= take
                remaining -= take
                if count == 0:
                    queues[onu].popleft()
                else:
                    queues[onu][0] = (arr_cycle, count, measured)

        if int(served_this_cycle.sum()) > p.packet_capacity_int:
            sanity["capacity_violations"] += 1

        # Generate arrivals after service, creating one-cycle REPORT-to-GRANT offset.
        if arrival_mode == "poisson":
            arrivals = rng.poisson(lambdas).astype(int)
        elif arrival_mode == "bursty":
            # Markov ON/OFF state update.
            turn_off = (burst_state) & (rng.random(p.n_onu) < p.burst_p_on_to_off)
            turn_on = (~burst_state) & (rng.random(p.n_onu) < p.burst_p_off_to_on)
            burst_state[turn_off] = False
            burst_state[turn_on] = True
            rates = np.where(burst_state, p.burst_factor * lambdas, burst_off_factor * lambdas)
            arrivals = rng.poisson(rates).astype(int)
        else:
            raise ValueError(f"Unknown arrival_mode: {arrival_mode}")

        measured_arrival = cycle >= p.warmup_cycles
        for onu, a in enumerate(arrivals):
            if a > 0:
                queues[onu].append((cycle, int(a), measured_arrival))
                qlen[onu] += int(a)

        if np.any(qlen < 0):
            sanity["negative_queue_violations"] += 1

        # The REPORT sent after arrivals becomes next cycle's grant input.
        reported_queue = qlen.copy()

        if cycle >= p.warmup_cycles:
            generated_measured += arrivals
            generated_capacity_after_warmup += int(arrivals.sum())
            served_capacity_after_warmup += int(served_this_cycle.sum())
            granted_after_warmup += int(grants.sum())
            wasted_capacity_after_warmup += max(p.packet_capacity_int - int(served_this_cycle.sum()), 0)
            total_queue_series.append(int(qlen.sum()))
            heavy_queue_series.append(int(qlen[:p.heavy_count].sum()))
            sanity["max_queue_seen"] = max(int(sanity["max_queue_seen"]), int(qlen.sum()))

            if (cycle - p.warmup_cycles) % 100 == 0:
                queue_samples.append({
                    "cycle": cycle,
                    "algorithm": algorithm,
                    "traffic_case": traffic_case,
                    "arrival_mode": arrival_mode,
                    "rho": rho,
                    "seed": seed,
                    "total_queue": int(qlen.sum()),
                    "heavy_queue": int(qlen[:p.heavy_count].sum()),
                    "medium_queue": int(qlen[p.heavy_count:p.heavy_count + p.medium_count].sum()),
                    "light_queue": int(qlen[-p.light_count:].sum()),
                })

            if trace_ml and ((cycle - p.warmup_cycles) % trace_every == 0):
                for onu in range(p.n_onu):
                    ml_rows.append({
                        "cycle": cycle,
                        "seed": seed,
                        "rho": rho,
                        "algorithm": algorithm,
                        "traffic_case": traffic_case,
                        "arrival_mode": arrival_mode,
                        "onu_id": onu + 1,
                        "onu_class": classes[onu],
                        "lambda_packets_per_cycle": float(lambdas[onu]),
                        "queue_before_grant": int(q_before_grant[onu]),
                        "reported_queue_previous_cycle": int(reported_queue[onu]),
                        "grant_packets": int(grants[onu]),
                        "served_packets": int(served_this_cycle[onu]),
                        "arrivals_packets": int(arrivals[onu]),
                        "queue_after_arrival": int(qlen[onu]),
                        "generated_cumulative": int(generated_measured[onu]),
                        "served_measured_cumulative": int(served_measured[onu]),
                    })

    measured_cycles = max(p.num_cycles - p.warmup_cycles, 1)
    q_slope = slope_per_cycle(total_queue_series)
    heavy_q_slope = slope_per_cycle(heavy_queue_series)
    final_queue = int(total_queue_series[-1]) if total_queue_series else int(qlen.sum())
    final_heavy_queue = int(heavy_queue_series[-1]) if heavy_queue_series else int(qlen[:p.heavy_count].sum())

    satisfaction = np.divide(
        served_measured,
        np.maximum(generated_measured, 1),
        out=np.zeros_like(served_measured, dtype=float),
        where=generated_measured > 0,
    )

    avg_delay_ms = average_delay_from_hist(delay_hist, p)
    p95_delay_ms = percentile_from_hist(delay_hist, 95, p)
    p99_delay_ms = percentile_from_hist(delay_hist, 99, p)
    max_delay_ms = max_delay_from_hist(delay_hist, p)

    unstable = bool(
        (heavy_q_slope > p.unstable_slope_packets_per_cycle and final_heavy_queue > p.unstable_final_queue_packets)
        or (q_slope > p.unstable_slope_packets_per_cycle and final_queue > p.unstable_final_queue_packets)
    )

    summary = {
        "algorithm": algorithm,
        "traffic_case": traffic_case,
        "arrival_mode": arrival_mode,
        "rho": float(rho),
        "seed": int(seed),
        "num_cycles": int(p.num_cycles),
        "warmup_cycles": int(p.warmup_cycles),
        "packet_capacity_int": int(p.packet_capacity_int),
        "w_max_packets": int(p.w_max_packets),
        "generated_packets_per_cycle": generated_capacity_after_warmup / measured_cycles,
        "served_packets_per_cycle": served_capacity_after_warmup / measured_cycles,
        "throughput_packets_per_cycle": served_capacity_after_warmup / measured_cycles,
        "utilization": served_capacity_after_warmup / (p.packet_capacity_int * measured_cycles),
        "granted_packets_per_cycle": granted_after_warmup / measured_cycles,
        "wasted_capacity_packets_per_cycle": wasted_capacity_after_warmup / measured_cycles,
        "avg_delay_ms": avg_delay_ms,
        "p95_delay_ms": p95_delay_ms,
        "p99_delay_ms": p99_delay_ms,
        "max_delay_ms": max_delay_ms,
        "delay_floor_ms": p.delay_floor_us / 1000.0,
        "total_queue_slope_packets_per_cycle": q_slope,
        "heavy_queue_slope_packets_per_cycle": heavy_q_slope,
        "final_total_queue_packets": final_queue,
        "final_heavy_queue_packets": final_heavy_queue,
        "demand_normalized_jain_fairness": jain_fairness(satisfaction),
        "unstable_flag": unstable,
        "measured_delay_packets": int(sum(delay_hist.values())),
        "generated_measured_packets": int(generated_measured.sum()),
        "served_measured_packets": int(served_measured.sum()),
    }

    per_onu_rows = []
    for onu in range(p.n_onu):
        per_onu_rows.append({
            "algorithm": algorithm,
            "traffic_case": traffic_case,
            "arrival_mode": arrival_mode,
            "rho": float(rho),
            "seed": int(seed),
            "onu_id": onu + 1,
            "onu_class": classes[onu],
            "lambda_packets_per_cycle": float(lambdas[onu]),
            "generated_packets": int(generated_measured[onu]),
            "served_packets": int(served_measured[onu]),
            "satisfaction_ratio": float(satisfaction[onu]),
            "final_queue_packets": int(qlen[onu]),
        })

    return SimulationResult(
        summary=summary,
        per_onu=pd.DataFrame(per_onu_rows),
        stability_samples=pd.DataFrame(queue_samples),
        ml_trace=pd.DataFrame(ml_rows) if trace_ml else None,
        sanity=sanity,
    )


# ---------------------------------------------------------------------------
# Theory and verification tables
# ---------------------------------------------------------------------------

def theory_threshold_table(p: EPONParams) -> pd.DataFrame:
    weights = traffic_weights(p, "asymmetric")
    heavy_share = weights[0]
    heavy_lambda_per_rho = heavy_share * p.packet_capacity_float
    threshold = p.w_max_packets / heavy_lambda_per_rho

    rows = []
    for rho in list(p.load_values) + [round(threshold, 4)]:
        lam = heavy_lambda_per_rho * rho
        rows.append({
            "rho": float(rho),
            "heavy_lambda_packets_per_cycle": lam,
            "service_cap_packets_per_cycle": p.w_max_packets,
            "lambda_minus_service": lam - p.w_max_packets,
            "theory_status": "unstable" if lam > p.w_max_packets else "stable_or_boundary",
            "threshold_rho": threshold,
        })
    return pd.DataFrame(rows).sort_values("rho").drop_duplicates(subset=["rho"])


def make_stability_map(summary_df: pd.DataFrame) -> pd.DataFrame:
    grouped = summary_df.groupby(["traffic_case", "arrival_mode", "algorithm", "rho"], as_index=False).agg(
        unstable_rate=("unstable_flag", "mean"),
        heavy_queue_slope=("heavy_queue_slope_packets_per_cycle", "mean"),
        avg_delay_ms=("avg_delay_ms", "mean"),
        p99_delay_ms=("p99_delay_ms", "mean"),
        utilization=("utilization", "mean"),
        fairness=("demand_normalized_jain_fairness", "mean"),
    )
    grouped["stability_label"] = np.where(grouped["unstable_rate"] >= 0.5, "unstable", "stable")
    return grouped


def aggregate_results(summary_rows: List[Dict[str, float]], per_onu_frames: List[pd.DataFrame]) -> Tuple[pd.DataFrame, pd.DataFrame]:
    summary_df = pd.DataFrame(summary_rows)
    per_onu_df = pd.concat(per_onu_frames, ignore_index=True) if per_onu_frames else pd.DataFrame()
    return summary_df, per_onu_df


def aggregate_seed_means(summary_df: pd.DataFrame) -> pd.DataFrame:
    numeric_cols = summary_df.select_dtypes(include=[np.number, bool]).columns.tolist()
    group_cols = ["traffic_case", "arrival_mode", "algorithm", "rho"]
    agg = summary_df.groupby(group_cols, as_index=False)[numeric_cols].mean(numeric_only=True)
    # Drop meaningless averaged seed/num cycle columns if present.
    for col in ["seed"]:
        if col in agg.columns:
            agg = agg.drop(columns=[col])
    return agg


# ---------------------------------------------------------------------------
# Robustness modules
# ---------------------------------------------------------------------------

def run_main_sweep(p: EPONParams, export_ml: bool = False) -> Tuple[pd.DataFrame, pd.DataFrame, pd.DataFrame, List[Dict[str, object]]]:
    summary_rows = []
    per_onu_frames = []
    stability_frames = []
    ml_frames = []
    sanity_rows = []

    for traffic_case in TRAFFIC_CASES:
        for algorithm in ALGORITHMS:
            for rho in p.load_values:
                for seed in p.seeds:
                    trace_ml = bool(export_ml and traffic_case == "asymmetric" and rho in (0.47, 0.5, 0.7) and seed == p.seeds[0])
                    res = run_one_simulation(
                        p, algorithm, float(rho), traffic_case, int(seed),
                        arrival_mode="poisson", trace_ml=trace_ml, trace_every=5,
                    )
                    summary_rows.append(res.summary)
                    per_onu_frames.append(res.per_onu)
                    stability_frames.append(res.stability_samples)
                    if res.ml_trace is not None and not res.ml_trace.empty:
                        ml_frames.append(res.ml_trace)
                    sanity_rows.append({
                        "algorithm": algorithm,
                        "traffic_case": traffic_case,
                        "rho": rho,
                        "seed": seed,
                        **res.sanity,
                    })
                    print(f"main: traffic={traffic_case:10s} alg={algorithm:22s} rho={rho:.2f} seed={seed}")

    summary_df, per_onu_df = aggregate_results(summary_rows, per_onu_frames)
    stability_df = pd.concat(stability_frames, ignore_index=True) if stability_frames else pd.DataFrame()
    ml_df = pd.concat(ml_frames, ignore_index=True) if ml_frames else pd.DataFrame()
    return summary_df, per_onu_df, stability_df, sanity_rows, ml_df


def run_asymmetry_sweep(p: EPONParams) -> pd.DataFrame:
    rows = []
    # Heavy ONU weights around the baseline h=4.0.
    heavy_weights = [2.0, 3.0, 4.0, 5.0, 6.0]
    rho_values = [0.3, 0.47, 0.5, 0.7]
    algs = ["limited", "excess_redistribution", "demand_proportional"]
    seeds = p.seeds[: min(3, len(p.seeds))]
    rp = replace(p, num_cycles=min(p.num_cycles, 4000), warmup_cycles=min(p.warmup_cycles, 500))

    for hw in heavy_weights:
        for rho in rho_values:
            for alg in algs:
                for seed in seeds:
                    res = run_one_simulation(rp, alg, rho, "asymmetric", int(seed), heavy_weight=hw)
                    row = dict(res.summary)
                    row["robustness_test"] = "asymmetry_sweep"
                    row["heavy_weight"] = hw
                    rows.append(row)
                    print(f"asymmetry: h={hw:.1f} alg={alg:22s} rho={rho:.2f} seed={seed}")
    return pd.DataFrame(rows)


def run_cycle_sensitivity(p: EPONParams) -> pd.DataFrame:
    rows = []
    cycle_values = [1000.0, 2000.0, 4000.0]
    rho_values = [0.3, 0.47, 0.5, 0.7]
    algs = ["limited", "excess_redistribution", "demand_proportional"]
    seeds = p.seeds[: min(3, len(p.seeds))]

    for tcyc in cycle_values:
        cp = replace(
            p,
            t_cycle_us=tcyc,
            num_cycles=min(p.num_cycles, 4000),
            warmup_cycles=min(p.warmup_cycles, 500),
        )
        for rho in rho_values:
            for alg in algs:
                for seed in seeds:
                    res = run_one_simulation(cp, alg, rho, "asymmetric", int(seed))
                    row = dict(res.summary)
                    row["robustness_test"] = "cycle_sensitivity"
                    row["t_cycle_us_test"] = tcyc
                    row["packet_capacity_int_test"] = cp.packet_capacity_int
                    row["w_max_packets_test"] = cp.w_max_packets
                    rows.append(row)
                    print(f"cycle: T={tcyc:.0f} alg={alg:22s} rho={rho:.2f} seed={seed}")
    return pd.DataFrame(rows)


def run_bursty_subset(p: EPONParams) -> pd.DataFrame:
    rows = []
    rho_values = [0.3, 0.47, 0.5, 0.7]
    algs = ["limited", "excess_redistribution", "demand_proportional"]
    seeds = p.seeds[: min(3, len(p.seeds))]
    bp = replace(p, num_cycles=min(p.num_cycles, 5000), warmup_cycles=min(p.warmup_cycles, 500))

    for rho in rho_values:
        for alg in algs:
            for seed in seeds:
                res = run_one_simulation(bp, alg, rho, "asymmetric", int(seed), arrival_mode="bursty")
                row = dict(res.summary)
                row["robustness_test"] = "bursty_subset"
                rows.append(row)
                print(f"bursty: alg={alg:22s} rho={rho:.2f} seed={seed}")
    return pd.DataFrame(rows)


def run_critical_seed_extension(p: EPONParams) -> pd.DataFrame:
    rows = []
    rho_values = [0.43, 0.45, 0.47, 0.49, 0.50, 0.53]
    algs = ["fixed_equal", "limited", "excess_redistribution"]
    seeds = tuple(range(1, 21))
    cp = replace(p, num_cycles=max(p.num_cycles, 10000), warmup_cycles=max(p.warmup_cycles, 1000), seeds=seeds)

    for rho in rho_values:
        for alg in algs:
            for seed in seeds:
                res = run_one_simulation(cp, alg, rho, "asymmetric", int(seed))
                row = dict(res.summary)
                row["robustness_test"] = "critical_seed_extension"
                rows.append(row)
                print(f"critical: alg={alg:22s} rho={rho:.2f} seed={seed}")
    return pd.DataFrame(rows)


# ---------------------------------------------------------------------------
# Plots
# ---------------------------------------------------------------------------

def save_plots(out: Path, p: EPONParams, summary_df: pd.DataFrame, stability_map: pd.DataFrame, queue_samples: pd.DataFrame) -> None:
    if plt is None:
        print("matplotlib not available; skipping figures")
        return

    figdir = out / "figures"

    # Average delay vs load for asymmetric traffic.
    mean_df = aggregate_seed_means(summary_df)
    for traffic_case in TRAFFIC_CASES:
        sub = mean_df[(mean_df["traffic_case"] == traffic_case) & (mean_df["arrival_mode"] == "poisson")]
        if sub.empty:
            continue
        plt.figure(figsize=(8, 5))
        for alg in ALGORITHMS:
            a = sub[sub["algorithm"] == alg].sort_values("rho")
            if not a.empty:
                plt.plot(a["rho"], a["avg_delay_ms"], marker="o", label=alg)
        plt.xlabel("Offered load rho")
        plt.ylabel("Average delay (ms)")
        plt.title(f"Average delay vs load ({traffic_case})")
        plt.grid(True, alpha=0.3)
        plt.legend()
        plt.tight_layout()
        plt.savefig(figdir / f"avg_delay_vs_load_{traffic_case}.png", dpi=200)
        plt.close()

    # Heavy queue slope vs load for asymmetric traffic.
    sub = mean_df[(mean_df["traffic_case"] == "asymmetric") & (mean_df["arrival_mode"] == "poisson")]
    if not sub.empty:
        plt.figure(figsize=(8, 5))
        for alg in ALGORITHMS:
            a = sub[sub["algorithm"] == alg].sort_values("rho")
            if not a.empty:
                plt.plot(a["rho"], a["heavy_queue_slope_packets_per_cycle"], marker="o", label=alg)
        threshold = p.w_max_packets / (traffic_weights(p, "asymmetric")[0] * p.packet_capacity_float)
        plt.axvline(threshold, linestyle="--", label=f"Theory threshold ≈ {threshold:.2f}")
        plt.xlabel("Offered load rho")
        plt.ylabel("Heavy queue slope (packets/cycle)")
        plt.title("Failure diagnosis: heavy queue growth around service-cap threshold")
        plt.grid(True, alpha=0.3)
        plt.legend()
        plt.tight_layout()
        plt.savefig(figdir / "heavy_queue_slope_threshold.png", dpi=200)
        plt.close()

    # Stability map heatmap for asymmetric Poisson.
    sm = stability_map[(stability_map["traffic_case"] == "asymmetric") & (stability_map["arrival_mode"] == "poisson")]
    if not sm.empty:
        pivot = sm.pivot(index="algorithm", columns="rho", values="unstable_rate").reindex(ALGORITHMS)
        plt.figure(figsize=(9, 4.8))
        plt.imshow(pivot.fillna(0).values, aspect="auto", vmin=0, vmax=1)
        plt.colorbar(label="Unstable seed fraction")
        plt.yticks(np.arange(len(pivot.index)), pivot.index)
        plt.xticks(np.arange(len(pivot.columns)), [f"{c:.2f}" for c in pivot.columns])
        plt.xlabel("Offered load rho")
        plt.ylabel("Algorithm")
        plt.title("Stability region map under asymmetric traffic")
        plt.tight_layout()
        plt.savefig(figdir / "stability_region_map_asymmetric.png", dpi=200)
        plt.close()

    # Queue evolution samples at rho around 0.5.
    if not queue_samples.empty:
        qs = queue_samples[
            (queue_samples["traffic_case"] == "asymmetric")
            & (queue_samples["arrival_mode"] == "poisson")
            & (np.isclose(queue_samples["rho"], 0.5))
            & (queue_samples["seed"] == p.seeds[0])
        ]
        if not qs.empty:
            plt.figure(figsize=(8, 5))
            for alg in ALGORITHMS:
                a = qs[qs["algorithm"] == alg].sort_values("cycle")
                if not a.empty:
                    plt.plot(a["cycle"], a["heavy_queue"], label=alg)
            plt.xlabel("Cycle")
            plt.ylabel("Heavy ONU group queue (packets)")
            plt.title("Queue evolution near the collapse region, rho = 0.5")
            plt.grid(True, alpha=0.3)
            plt.legend()
            plt.tight_layout()
            plt.savefig(figdir / "queue_evolution_rho_0_5.png", dpi=200)
            plt.close()


# ---------------------------------------------------------------------------
# Sanity, comparison, reports
# ---------------------------------------------------------------------------

def write_sanity_report(out: Path, p: EPONParams, sanity_rows: List[Dict[str, object]], theory_df: pd.DataFrame) -> None:
    report = []
    report.append("EPON DBA Python Verification - Sanity Report")
    report.append("=" * 52)
    report.append("")
    report.append(f"N ONUs: {p.n_onu}")
    report.append(f"T_cycle_us: {p.t_cycle_us}")
    report.append(f"Data time us: {p.data_time_us}")
    report.append(f"Packet time us: {p.packet_time_us}")
    report.append(f"Packet capacity float: {p.packet_capacity_float:.4f}")
    report.append(f"Packet capacity int: {p.packet_capacity_int}")
    report.append(f"W_max_us: {p.w_max_us}")
    report.append(f"W_max packets: {p.w_max_packets}")
    report.append(f"Delay floor: {p.delay_floor_us / 1000:.3f} ms")
    report.append("")

    threshold = theory_df["threshold_rho"].iloc[0]
    report.append(f"Analytical heavy ONU instability threshold rho ≈ {threshold:.4f}")
    report.append("")

    s = pd.DataFrame(sanity_rows)
    if s.empty:
        report.append("No sanity rows recorded.")
    else:
        report.append("Sanity checks:")
        report.append(f"  Negative queue violations: {int(s['negative_queue_violations'].sum())}")
        report.append(f"  Served capacity violations: {int(s['capacity_violations'].sum())}")
        report.append(f"  Grant capacity violations: {int(s['grant_capacity_violations'].sum())}")
        min_delay = s["min_delay_cycle_seen"].dropna()
        if not min_delay.empty:
            report.append(f"  Minimum delay cycle seen: {int(min_delay.min())}")
            if int(min_delay.min()) >= 1:
                report.append("  Delay floor check: PASS")
            else:
                report.append("  Delay floor check: FAIL")
        report.append(f"  Maximum total queue seen: {int(s['max_queue_seen'].max())}")

    (out / "sanity_report.txt").write_text("\n".join(report), encoding="utf-8")


def compare_with_matlab(py_summary: pd.DataFrame, matlab_csv: Optional[str], out: Path) -> None:
    if not matlab_csv:
        return
    path = Path(matlab_csv)
    if not path.exists():
        print(f"MATLAB CSV not found: {matlab_csv}")
        return

    mat = pd.read_csv(path)
    info_lines = []
    info_lines.append("MATLAB/Python comparison report")
    info_lines.append("=" * 34)
    info_lines.append(f"MATLAB CSV: {path}")
    info_lines.append(f"MATLAB columns: {list(mat.columns)}")
    info_lines.append(f"Python columns: {list(py_summary.columns)}")
    info_lines.append("")

    # Try flexible column mapping.
    possible = {
        "algorithm": ["algorithm", "alg", "Algorithm", "DBA", "scheme"],
        "traffic_case": ["traffic_case", "traffic", "Traffic", "case"],
        "rho": ["rho", "load", "offered_load", "Load"],
        "avg_delay_ms": ["avg_delay_ms", "average_delay_ms", "avgDelayMs", "AverageDelay_ms"],
        "utilization": ["utilization", "Utilization"],
    }

    mapping = {}
    for target, candidates in possible.items():
        for c in candidates:
            if c in mat.columns:
                mapping[target] = c
                break

    if not all(k in mapping for k in ["algorithm", "traffic_case", "rho"]):
        info_lines.append("Could not auto-merge because key columns were not recognized.")
        (out / "matlab_python_comparison.txt").write_text("\n".join(info_lines), encoding="utf-8")
        return

    mat2 = mat.rename(columns={v: k for k, v in mapping.items()})
    py_mean = aggregate_seed_means(py_summary)
    py_mean = py_mean[py_mean["arrival_mode"] == "poisson"]
    merged = pd.merge(mat2, py_mean, on=["algorithm", "traffic_case", "rho"], suffixes=("_matlab", "_python"))

    if merged.empty:
        info_lines.append("Merge produced no rows. Check algorithm names and traffic labels.")
    else:
        if "avg_delay_ms_matlab" in merged.columns and "avg_delay_ms_python" in merged.columns:
            merged["avg_delay_abs_diff_ms"] = (merged["avg_delay_ms_matlab"] - merged["avg_delay_ms_python"]).abs()
        if "utilization_matlab" in merged.columns and "utilization_python" in merged.columns:
            merged["utilization_abs_diff"] = (merged["utilization_matlab"] - merged["utilization_python"]).abs()
        merged.to_csv(out / "matlab_python_comparison.csv", index=False)
        info_lines.append(f"Merged rows: {len(merged)}")
        info_lines.append("Saved matlab_python_comparison.csv")

    (out / "matlab_python_comparison.txt").write_text("\n".join(info_lines), encoding="utf-8")


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    """Notebook-safe argument parsing.

    Google Colab/Jupyter injects hidden arguments such as:
        -f /root/.local/share/jupyter/runtime/kernel-xxxx.json

    A normal parser.parse_args() crashes on those arguments. This function uses
    parse_known_args() and also accepts an explicit argv list so notebooks can call
    main([]) or main(["--profile", "quick"]).
    """
    parser = argparse.ArgumentParser(description="Full independent Python verification for fixed-cycle EPON DBA thesis results.")
    parser.add_argument("--profile", choices=["quick", "defense", "full"], default="defense",
                        help="quick is for smoke testing; defense is balanced; full uses 10000 cycles.")
    parser.add_argument("--output-dir", default=None, help="Override output directory.")
    parser.add_argument("--export-ml", action="store_true", help="Export selected ML-ready cycle-level traces.")
    parser.add_argument("--skip-robustness", action="store_true", help="Only run main sweep and theory/sanity checks.")
    parser.add_argument("--matlab-csv", default=None, help="Optional MATLAB summary_results.csv for comparison.")

    args, unknown = parser.parse_known_args(argv)
    if unknown:
        print(f"[Info] Ignoring notebook/Jupyter arguments: {unknown}")
    return args


def main() -> None:
    args = parse_args()
    p = params_for_profile(args.profile)
    if args.output_dir:
        p = replace(p, output_dir=args.output_dir)

    out = Path(p.output_dir)
    ensure_dirs(out)

    print("EPON DBA Full Independent Python Verification")
    print("=" * 52)
    print(f"profile={args.profile}")
    print(f"output={out}")
    print(f"N={p.n_onu}, T_cycle={p.t_cycle_us} us, data_time={p.data_time_us} us")
    print(f"packet_capacity={p.packet_capacity_float:.3f} float, {p.packet_capacity_int} int")
    print(f"W_max={p.w_max_us} us -> {p.w_max_packets} packets/cycle")
    print(f"cycles={p.num_cycles}, warmup={p.warmup_cycles}, seeds={p.seeds}")
    print("")

    theory_df = theory_threshold_table(p)
    theory_df.to_csv(out / "theory_threshold.csv", index=False)

    summary_df, per_onu_df, queue_samples_df, sanity_rows, ml_df = run_main_sweep(p, export_ml=args.export_ml)
    summary_df.to_csv(out / "summary_results_python_raw_seeds.csv", index=False)
    per_onu_df.to_csv(out / "per_onu_summary.csv", index=False)
    if not queue_samples_df.empty:
        queue_samples_df.to_csv(out / "queue_evolution_samples.csv", index=False)

    seed_mean_df = aggregate_seed_means(summary_df)
    seed_mean_df.to_csv(out / "summary_results_python.csv", index=False)

    stability_map = make_stability_map(summary_df)
    stability_map.to_csv(out / "stability_map.csv", index=False)

    if args.export_ml and not ml_df.empty:
        ml_path = out / "ml_ready_traces.csv.gz"
        ml_df.to_csv(ml_path, index=False, compression="gzip")
        print(f"ML-ready trace saved: {ml_path}")

    robustness_frames = []
    if not args.skip_robustness:
        asym = run_asymmetry_sweep(p)
        asym.to_csv(out / "robustness_asymmetry_sweep.csv", index=False)
        robustness_frames.append(asym)

        cyc = run_cycle_sensitivity(p)
        cyc.to_csv(out / "robustness_cycle_sensitivity.csv", index=False)
        robustness_frames.append(cyc)

        burst = run_bursty_subset(p)
        burst.to_csv(out / "robustness_bursty_subset.csv", index=False)
        robustness_frames.append(burst)

        crit = run_critical_seed_extension(p)
        crit.to_csv(out / "robustness_critical_seed_extension.csv", index=False)
        robustness_frames.append(crit)

        if robustness_frames:
            pd.concat(robustness_frames, ignore_index=True).to_csv(out / "robustness_all.csv", index=False)

    write_sanity_report(out, p, sanity_rows, theory_df)
    compare_with_matlab(summary_df, args.matlab_csv, out)
    save_plots(out, p, summary_df, stability_map, queue_samples_df)

    print("")
    print("Verification complete.")
    print(f"Main summary: {out / 'summary_results_python.csv'}")
    print(f"Stability map: {out / 'stability_map.csv'}")
    print(f"Theory threshold: {out / 'theory_threshold.csv'}")
    print(f"Sanity report: {out / 'sanity_report.txt'}")
    print(f"Figures: {out / 'figures'}")


if __name__ == "__main__":
    main()
