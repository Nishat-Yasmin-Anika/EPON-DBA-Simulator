EPON DBA Extra Robustness Package
=================================

Place all files in the same MATLAB folder as:
  params_epon.m
  run_epon_simulator.m
  main_epon.m

Recommended run order:
  1) run_sanity_tests
  2) run_extra_asymmetry_sweep
  3) plot_extra_robustness_results
  4) run_extra_cycle_sensitivity
  5) plot_extra_robustness_results
  6) run_extra_bursty_subset
  7) plot_extra_robustness_results
  8) run_extra_critical_seed_extension
  9) plot_extra_robustness_results

Most important script:
  run_extra_asymmetry_sweep.m

Default settings use 5000 cycles for robustness sweeps to reduce runtime,
except critical_seed_extension, which uses the full 10000 cycles to match the
main thesis run.

If you want maximum precision, open each script and set:
  useFullCycles = true;

Outputs:
  extra_results/asymmetry_sweep/*.csv
  extra_results/cycle_sensitivity/*.csv
  extra_results/bursty_subset/*.csv
  extra_results/critical_seed_extension/*.csv
  extra_results/sanity_tests/*.csv, *.txt
  extra_results/figures/*.png

Thesis wording:
  These are robustness checks, not replacement main results.
  Use them to defend against accusations of one-pattern cherry-picking.
