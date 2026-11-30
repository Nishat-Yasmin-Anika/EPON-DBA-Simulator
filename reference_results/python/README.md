# Supplied Python output archive

These files were extracted unchanged from `epon_extra_robustness_package.zip`, directory `epon_python_full_verification_package/py_verification_colab/`. They are historical outputs, not regenerated here. The original four-method labels are `fixed_equal`, `limited`, `demand_proportional`, `excess_redistribution`. The main saved table indicates 10,000 cycles and 1,000 warm-up cycles. The precise command and environment used to generate this archive were not supplied. The source is an earlier four-method implementation; it does not establish reproducibility of later five-method thesis figures.

| File | Rows / purpose |
|---|---|
| `summary_results_python.csv` | 72 seed-averaged cases |
| `summary_results_python_raw_seeds.csv` | 360 seed-level runs |
| `per_onu_summary.csv` | 5,760 per-ONU records |
| `queue_evolution_samples.csv` | 32,400 sampled queue records |
| `stability_map.csv` | 72 method/traffic/load cases |
| `theory_threshold.csv` | 10 analytical records |
| `robustness_asymmetry_sweep.csv` | 180 runs |
| `robustness_cycle_sensitivity.csv` | 108 runs |
| `robustness_bursty_subset.csv` | 36 runs |
| `robustness_critical_seed_extension.csv` | 360 runs |
| `robustness_all.csv` | 684 combined robustness records; not independent additional runs |
| `ml_ready_traces.csv.gz` | Compressed supplied cycle-level traces; no trained ML model |
| `sanity_report.txt` | Original numerical sanity report |

## Figures

### Avg Delay Vs Load Asymmetric
![avg_delay_vs_load_asymmetric](figures/avg_delay_vs_load_asymmetric.png)

### Avg Delay Vs Load Symmetric
![avg_delay_vs_load_symmetric](figures/avg_delay_vs_load_symmetric.png)

### Heavy Queue Slope Threshold
![heavy_queue_slope_threshold](figures/heavy_queue_slope_threshold.png)

### Queue Evolution Rho 0 5
![queue_evolution_rho_0_5](figures/queue_evolution_rho_0_5.png)

### Stability Region Map Asymmetric
![stability_region_map_asymmetric](figures/stability_region_map_asymmetric.png)
