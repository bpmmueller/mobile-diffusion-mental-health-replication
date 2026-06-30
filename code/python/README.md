# Python Code

The Python scripts support source-data cleaning, panel construction, audit
tables, and paper-facing figures.

Run scripts from the repository root, for example:

```bash
python code/python/01_clean_gbd_long.py
```

Main files:

- `01_clean_gbd_long.py`: cleans IHME/GBD source exports into a long outcome dataset.
- `02_clean_ict_gdp.py`: cleans ICT exposure variables and GDP controls.
- `03_build_country_crosswalk_and_panel.py`: builds the country crosswalk and merged analysis panel.
- `04_panel_audit_descriptive_tables.py`: audits the merged panel.
- `05_first_descriptive_figures.py`: creates first descriptive figures.
- `06_twfe_003_coefficient_plots.py`: creates TWFE age-sex coefficient plots.
- `07_statcounter_data_pilot.py`: downloads and reshapes StatCounter social-media referral shares.
- `08_statcounter_standalone_descriptives.py`: creates StatCounter descriptive outputs.
- `09_merge_statcounter_analysis_panel.py`: creates annual and biennial StatCounter sidecars.
- `10_mobile_facebook_overlays.py`: creates mobile/Facebook descriptive overlays.
- `11_did_cohort_landscape.py`: consolidates DID cohort-level outputs.
- `12_paper_did021_figures_tables.py`: creates paper-facing DID_021 figures and tables.
- `13_paper_context_and_contrast_figures.py`: creates context and contrast figures.
- `14_paper_appendix_event_study.py`: creates the appendix event-study figure.
- `17_mobile75_cohort_paths_figure.py`: creates the mobile-75 cohort path figure.
- `18_statcounter_referrals_single_figure.py`: creates the standalone StatCounter referral figure.

