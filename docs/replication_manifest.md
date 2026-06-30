# Replication Manifest

## Main Pipeline

1. Place source files under `data/raw/` as documented in `docs/data_sources.md`.
2. Run the Python cleaning pipeline:

```bash
python code/python/01_clean_gbd_long.py
python code/python/02_clean_ict_gdp.py
python code/python/03_build_country_crosswalk_and_panel.py
python code/python/04_panel_audit_descriptive_tables.py
python code/python/05_first_descriptive_figures.py
python code/python/07_statcounter_data_pilot.py
python code/python/08_statcounter_standalone_descriptives.py
python code/python/09_merge_statcounter_analysis_panel.py
```

3. Open Stata from the repository root and run:

```stata
do code/stata/00_master.do
```

4. Regenerate paper-facing figures and tables as needed:

```bash
python code/python/12_paper_did021_figures_tables.py
python code/python/13_paper_context_and_contrast_figures.py
python code/python/14_paper_appendix_event_study.py
python code/python/17_mobile75_cohort_paths_figure.py
python code/python/18_statcounter_referrals_single_figure.py
```

## Key Reference Outputs

Important paper-facing outputs are stored in `output_reference/`.

Tables:

- `paper_did021_female_depression_m75_cohort_table.csv`
- `paper_did021_female_depression_m75_cohort_table.tex`
- `paper_did021_post2010_pre2010_contrast_table.csv`
- `paper_did021_post2010_pre2010_contrast_table.tex`
- `did_021_cohort_landscape_clean.csv`
- `did_021_cohort_landscape_contrasts.csv`
- `twfe_001_continuous_mobile_primary.csv`
- `twfe_006_alternative_exposures.csv`
- `twfe_008_placebo_outcomes_mobile.csv`

Figures:

- `paper_mobile75_cohort_paths.png`
- `paper_statcounter_facebook_referrals_single.png`
- `Female_depression_m75_cohort_landscape.PNG`
- `post2010_pre2010_contrast.PNG`
- `Appendix_did016_g2012_female_depression_event_study.PNG`

Figure data:

- `output_reference/figures/figure_data/` contains CSV files used to draw
  selected paper and appendix figures.

## Notes

The repository is designed to document and reproduce the empirical workflow.
Because source GBD data are not redistributed here, a user cannot run the full
pipeline from this public repository alone without separately obtaining those
source files.
