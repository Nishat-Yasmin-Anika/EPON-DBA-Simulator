EPON DBA Full Python Verification Package
========================================

Main file:
  epon_full_verification.py

Purpose:
  Independent Python verification for the MATLAB EPON DBA thesis simulator.

It includes:
  1) Analytical threshold verification around rho ≈ 0.47
  2) Full fixed-cycle EPON queue simulation
  3) Four DBA rules:
       - fixed_equal
       - limited
       - demand_proportional
       - excess_redistribution
  4) Symmetric and asymmetric traffic
  5) Multiple random seeds
  6) Delay, p95, p99, max delay, throughput, utilization, wasted capacity
  7) Demand-normalized Jain fairness
  8) Queue growth slope and stability map
  9) Robustness tests:
       - asymmetry sweep
       - cycle sensitivity
       - bursty traffic subset
       - critical seed extension
  10) Optional ML-ready trace export

Run commands:
  python epon_full_verification.py --profile quick --skip-robustness
  python epon_full_verification.py --profile defense --export-ml
  python epon_full_verification.py --profile full --export-ml

Optional MATLAB comparison:
  python epon_full_verification.py --profile defense --matlab-csv results/summary_results.csv

Outputs:
  py_verification/summary_results_python.csv
  py_verification/summary_results_python_raw_seeds.csv
  py_verification/theory_threshold.csv
  py_verification/stability_map.csv
  py_verification/per_onu_summary.csv
  py_verification/sanity_report.txt
  py_verification/figures/*.png
  py_verification/ml_ready_traces.csv.gz  (only with --export-ml)

Defense wording:
  This Python code is not the main thesis simulator. It is an external verification
  layer to show that the MATLAB results are not one-tool dependent.
