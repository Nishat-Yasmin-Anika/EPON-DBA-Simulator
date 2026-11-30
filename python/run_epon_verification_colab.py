"""
Colab-safe runner for epon_full_verification.py

Put this file in the same folder as epon_full_verification.py, then run:

  !python run_epon_verification_colab.py

Edit PROFILE / EXPORT_ML / SKIP_ROBUSTNESS below as needed.
"""

import sys
import runpy
from pathlib import Path

# --------------------------
# User settings
# --------------------------
PROFILE = "quick"          # "quick", "defense", or "full"
EXPORT_ML = False          # True to export ML-ready traces
SKIP_ROBUSTNESS = True     # False for robustness package
OUTPUT_DIR = "py_verification_colab"

SCRIPT = Path("epon_full_verification.py")

if not SCRIPT.exists():
    raise FileNotFoundError(
        "epon_full_verification.py not found. Upload it to the same Colab folder first."
    )

args = [
    str(SCRIPT),
    "--profile", PROFILE,
    "--output-dir", OUTPUT_DIR,
]

if EXPORT_ML:
    args.append("--export-ml")

if SKIP_ROBUSTNESS:
    args.append("--skip-robustness")

# This removes Colab/Jupyter's hidden -f kernel.json argument.
sys.argv = args

print("[Colab runner] Running:", " ".join(sys.argv))
runpy.run_path(str(SCRIPT), run_name="__main__")
