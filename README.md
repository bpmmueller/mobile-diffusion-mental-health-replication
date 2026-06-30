# Replication Package

This repository contains public replication materials for the paper:

**Mobile Diffusion and Mental Health Burden: A Cross-Country Stress Test**

The package includes empirical code, documentation, and reference outputs from
the author's last run. It intentionally does **not** include raw IHME/GBD files
or the analysis-ready GBD-derived panel. See `docs/data_sources.md` and
`docs/public_release_data_permissions.md`.

## Quick Start

1. Install the required software listed in `docs/software_requirements.md`.
2. Obtain the source data described in `docs/data_sources.md`.
3. Place source files in the documented locations under `data/raw/`.
4. From the repository root, run the Python cleaning and figure scripts as
   needed, for example:

```bash
python code/python/01_clean_gbd_long.py
python code/python/02_clean_ict_gdp.py
python code/python/03_build_country_crosswalk_and_panel.py
```

5. Open Stata, change the working directory to the repository root, and run:

```stata
do code/stata/00_master.do
```

The Stata scripts write generated logs, tables, figures, and regression exports
to `outputs/`.

## Folder Structure

- `code/python`: Python scripts for data cleaning, audit tables, and paper figures.
- `code/stata`: Stata scripts for imports, TWFE models, staggered DID, and robustness checks.
- `data/raw`: placeholder folders for source data. Restricted or questionable raw data are not included.
- `data/derived`: generated cleaned source-level files.
- `data/analysis`: generated analysis-ready panels.
- `docs`: replication notes, data sources, permissions, and software requirements.
- `outputs`: generated outputs from a fresh run.
- `output_reference`: selected tables, figures, and regression exports from the author's last run.

## Public Data Note

The main mental-health outcomes are IHME Global Burden of Disease modeled
estimates. Because redistribution rights for the requested source files and
GBD-derived analysis panels should be verified with IHME terms, this public
package excludes those data files. The repository documents how the analysis
panel was constructed and includes code plus reference outputs.

