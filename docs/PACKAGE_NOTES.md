# Packaging and verification notes

- All ten supplied MATLAB source files are included. The core queueing model and configuration are unchanged.
- `average_seed_results.m` was referenced by the two drivers but absent. A replacement implements equal-weight seed aggregation and documents the saturation convention. The original helper is needed to establish exact historical equivalence.
- `main_epon.m` now saves the raw data using MATLAB v7.3 before plotting, to support large data and downstream scripts.
- `postprocess_final_strengthening.m` had a five-column table schema but only four inputs; the missing symbol column was restored.
- Added smoke tests, documentation, a schematic and a plot and CSV transcribed from thesis Table 5.1. No raw numerical results were fabricated.
- The additional ZIP supplies nine robustness MATLAB scripts and two versions of an earlier four-method Python verification implementation. The five-method controller source remains missing. Alpha replay is not a substitute for that controller.
- Full MATLAB and optional post-processing have not been executed in the packaging environment (MATLAB/Octave unavailable). MATLAB tests and CI are pending. Python quick verification completed; see PACKAGE_VALIDATION.md.
- The full thesis report and personal contact details are excluded. No license is assumed; confirm permission before publication.

- The 23 numbered thesis images were extracted without modification and the 16 numbered tables were exported as CSV. Table 1.1 is preserved despite template contamination; Table 1.2 has an inconsistent total. Both need author review. The Word logo and equation-layout tables are not research figures or numbered tables.
- Duplicate nested archives were omitted because their unpacked contents are included. The extra Word document contains workflow advice rather than code or research results; its script order is retained in the original robustness instructions.
