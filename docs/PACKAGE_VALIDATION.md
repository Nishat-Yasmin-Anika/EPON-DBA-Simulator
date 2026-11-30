# Package validation

Performed during assembly:

- Python 3.13.5, NumPy 2.3.5, pandas 2.2.3, Matplotlib 3.10.8; `MPLBACKEND=Agg`.
- Command: `python python/epon_full_verification.py --profile quick --skip-robustness --output-dir <temporary-directory>`.
- Exit code 0; 96 seed-level rows, four expected algorithm labels; zero reported negative queue, served capacity or grant capacity violations; delay floor PASS. See [actual quick-run report](python_quick_sanity_report.txt).
- Saved four-method main Python archive: 360 seed-level records; 72 averaged rows. Original result files were copied without modification.
- 23 original thesis images decoded and verified; 16 numbered tables extracted with caption indexes; archive and relative link checks performed.

Not performed: MATLAB execution, full Python run, rerunning robustness campaigns, comparing regenerated full outputs with historical files, reproducing the later fifth method. The fifth-method source is not present. The original missing MATLAB seed aggregator was reconstructed in the previous packaging pass; its exact historical equivalence is unverified.
