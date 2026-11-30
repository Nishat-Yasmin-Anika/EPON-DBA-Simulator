# Reproduction guide

1. Unzip and open this folder in MATLAB. Set Current Folder to the repository root.
2. Run `addpath('tests'); run_smoke_tests` to check seed matching, queue conservation, capacity, delay and aggregation. The tests are supplied but were not executed in the packaging environment.
3. Run `small_scale_test` to generate 16 summary rows from 32 reduced simulations under `results_quick/`. This configuration uses four ONUs and is not a reproduction of the thesis's 16-ONU study.
4. Run `main_epon` to generate 72 summary rows from 360 simulations under `results/`. The driver saves `raw_results_v73.mat` before plotting. Large packet-delay logs may require substantial memory and storage. Do not use the full configuration on a resource-constrained machine without checking memory.
5. Run `postprocess_examiner_ready`, then `examiner_ready_add_missing_outputs` after the full campaign. Optional `replay_alpha_fair_from_raw` uses already logged arrivals, starts with empty queues and applies a replay warm-up, so it is not identical to the primary campaign. Run it before the examiner postprocessor if alpha results are wanted there.
6. `postprocess_final_strengthening` is an alternative legacy reporting workflow.

The optional alpha script uses `prctile` and may require Statistics and Machine Learning Toolbox depending on MATLAB version. The main simulator uses `poissrnd` when available, otherwise a Knuth fallback. Keep the same MATLAB version and toolbox configuration for exact comparisons.

`reference_results/thesis_table_5_1.csv` is historical reported evidence. Compare regenerated outputs against it only after recording the environment and aggregation convention. No original MATLAB MAT files or full MATLAB generated tables were supplied. The supplied historical four-method Python outputs are separately archived. Never interpret the reference CSV as a fresh execution result.

A GitHub Actions workflow is included as an optional manually triggered smoke test; it has not been run. Review MathWorks runner availability and terms before enabling it.

## Additional supplied materials

Follow [Python instructions](../python/README.md) and [MATLAB robustness instructions](README_EXTRA_ROBUSTNESS.txt). Keep generated output under `generated/`, `extra_results/` or other ignored local output directories. The Python quick-run check is recorded in [PACKAGE_VALIDATION.md](PACKAGE_VALIDATION.md).
