# Stata Code

Run Stata from the repository root. The shared setup file is:

```stata
do code/stata/00_setup.do
```

The full Stata sequence can be run with:

```stata
do code/stata/00_master.do
```

The master script assumes that `data/analysis/analysis_panel_long.dta` or
`data/analysis/analysis_panel_long.csv` already exists. Build that file with
the Python cleaning pipeline or place the analysis panel there manually after
obtaining the restricted source data.

The Stata scripts write fresh outputs to:

- `outputs/logs`
- `outputs/tables`
- `outputs/figures`
- `outputs/regression_exports`

User-written Stata packages required by the scripts are listed in
`docs/software_requirements.md`.

