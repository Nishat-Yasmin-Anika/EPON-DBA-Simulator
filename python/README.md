# Independent Python verification

`epon_full_verification.py` is the supplied Colab-safe version; `legacy/epon_full_verification.py` preserves the earlier command-line version. They contain the same four allocation methods. The Colab-safe variant only changes argument parsing; neither includes Saturation-Aware DBA. `run_epon_verification_colab.py` is the original runner; use it from the `python/` directory, or use the main script from the repository root as shown below.

```bash
python -m pip install -r python/requirements.txt
python python/epon_full_verification.py --profile quick --skip-robustness --output-dir generated/python_quick
python python/epon_full_verification.py --profile full --export-ml --output-dir generated/python_full
```

The quick run uses 1,200 cycles, 200 warm-up cycles, two seeds, six loads, four methods and two traffic cases. Defense uses 5,000 cycles; full uses 10,000. Full runs can be resource-intensive. The original source includes optional MATLAB CSV comparison; results are not asserted to be numerically equivalent. Python uses 4 heavy, 4 medium and 8 light ONUs (weights 4:2:1); MATLAB uses 4 heavy, 6 medium and 6 light ONUs. Python's whole-packet capacity and queue-slope stability flag differ from MATLAB's time-window utilization and growth-ratio flag. Check units and metric definitions before comparisons. The Python output `utilization` uses its integer packet-capacity convention; `wasted_capacity_packets_per_cycle` is not the same as MATLAB's wasted scheduled time. No ML training is included; the optional trace export is for potential future work.

[Original instructions](README_PYTHON_VERIFICATION.txt) · [Saved historical results](../reference_results/python/README.md).
