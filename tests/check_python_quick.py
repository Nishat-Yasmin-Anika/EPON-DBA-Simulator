"""Check the reduced Python verification output (not historical results)."""
from pathlib import Path
import sys
import pandas as pd

out = Path(sys.argv[1])
d = pd.read_csv(out / "summary_results_python_raw_seeds.csv")
assert len(d) == 96
assert set(d.algorithm) == {"fixed_equal", "limited", "demand_proportional", "excess_redistribution"}
report = (out / "sanity_report.txt").read_text()
for check in ("Negative queue violations: 0", "Served capacity violations: 0", "Grant capacity violations: 0", "Delay floor check: PASS"):
    assert check in report, check
print("Python smoke output checks passed.")
