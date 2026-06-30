# Software Requirements

## Stata

The Stata code was written for Stata 17 or later and was run with Stata 18.

Required user-written Stata packages:

```stata
ssc install reghdfe, replace
ssc install ftools, replace
ssc install estout, replace
ssc install csdid, replace
ssc install drdid, replace
```

Some versions of `csdid` install `csdid_plot` automatically. If event-study
plots fail because `csdid_plot` is missing, update or reinstall `csdid`.

## Python

Python 3.10 or later is recommended.

Install the Python dependencies with:

```bash
pip install -r code/python/requirements.txt
```

The main packages are `pandas`, `numpy`, `openpyxl`, and `pillow`.

## Network Access

The StatCounter download script requires internet access. All other scripts can
run offline once the source files have been placed in `data/raw/`.

