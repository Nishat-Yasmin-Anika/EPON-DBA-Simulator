# Model and metrics

## Capacity and service boundary

The upstream data interval is `T_data = T_cycle - N*T_guard = 1920 µs`. The equal window is `W_max = T_data/N = 120 µs`. Whole-packet service is `floor(W_max/T_pkt) = 9` packets per ONU per cycle under the fixed and limited rules.

The normalized heavy-ONU traffic share is `0.10 / (4*0.10 + 6*0.05 + 6*0.0167)`. The offered arrival rate for a heavy ONU is `rho * (T_data/T_pkt) * heavy_share`. Equating this with the capped service rate yields `rho_boundary = 9 / ((1920/12.576)*(0.10/0.8002)) = 0.471718`. This is the boundary for the configured 16-ONU asymmetric profile, not the quick-run traffic profile. At equality, strict queue stability is not guaranteed.

## Measurements

- Delay: cycle-quantized FIFO waiting time plus 196 µs RTT, for served packets arriving after warm-up. Minimum modeled delay: 2.196 ms.
- Throughput: served packet count per measurement cycle multiplied by modeled packet bits, divided by cycle duration. It includes modeled overhead, not application goodput.
- Scheduled utilization: granted window divided by available data window. Actual utilization: used packet transmission window divided by data window.
- Waste: granted minus used time; unscheduled capacity is not counted as waste.
- Demand-normalized Jain fairness: Jain index of each ONU's clipped ratio of post-warm-up-arrival packets served to post-warm-up arrivals.
- Queue growth ratio: mean total queue in final third of measured cycles divided by max(mean total queue in first third, 1). The supplied simulator flags ratio > 2 as saturated.
- Seed aggregation: equal-weight arithmetic mean of per-run metrics, ignoring NaN. Mean of seed p95 values is not a pooled packet p95. Reconstructed summary saturation flag uses mean growth ratio > 2; seed-level flags remain available.

## Scientific boundaries

Fixed cycle, previous-cycle report, ideal upstream optical channel, fixed packet sizes, Poisson traffic and effectively unbounded FIFO queues. No full MPCP control exchange, ranging, adaptive IPACT polling, BER or optical receiver model. Exact random sequences can vary across MATLAB versions and Poisson implementations. Matched seeds should produce identical demand logs within the same environment.
