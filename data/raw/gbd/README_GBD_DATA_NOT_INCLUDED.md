# IHME/GBD Data Not Included

The public package does not include raw IHME Global Burden of Disease source
exports or the analysis-ready GBD-derived panel.

To rebuild the analysis panel, obtain the relevant GBD exports from IHME and
place them here with the filenames expected by `code/python/01_clean_gbd_long.py`:

- `GBD data all ages file 1 20250709.csv`
- `GBD data all ages file 2 20250709.csv`
- `Anxiety selfharm data Full 20250803.xlsx`
- `placebo/IHME data file #1.xlsx`
- `placebo/IHME data file #2.xlsx`
- `placebo/IHME data file #3.xlsx`
- `placebo/IHME data file #4.xlsx`
- `placebo/IHME data file #5.xlsx`

If filenames differ, edit the `SOURCES` list at the top of
`code/python/01_clean_gbd_long.py`.

