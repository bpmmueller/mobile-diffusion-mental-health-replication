* Social media, smartphones, and mental health
* Import clean GBD long CSV and save a Stata dataset
* Created: 2026-06-16

version 17
clear all
set more off
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/01_import_gbd_clean_long.log", replace text

local input_csv "$data_derived/gbd_clean_long.csv"
local output_dta "$data_derived/gbd_clean_long.dta"

capture confirm file "`input_csv'"
if _rc {
    di as error "Clean GBD CSV not found: `input_csv'"
    di as error "Run code/python/01_clean_gbd_long.py first."
    exit 601
}

import delimited using "`input_csv'", clear varnames(1) encoding("utf-8")

destring year age_start age_end val upper lower, replace force
compress

label var source_group "GBD source group"
label var source_file "External source file"
label var outcome_family "Outcome hierarchy family"
label var location_raw "GBD location label"
label var location_key "ASCII-normalized GBD location key"
label var year "Calendar year"
label var sex_raw "GBD sex label"
label var sex_std "Standardized sex"
label var age_raw "GBD age label"
label var age_std "Standardized age group"
label var age_start "Age-group start"
label var age_end "Age-group end"
label var cause_raw "GBD cause label"
label var cause_std "Standardized cause"
label var measure_raw "GBD measure label"
label var measure_std "Standardized measure"
label var metric_raw "GBD metric label"
label var metric_std "Standardized metric"
label var val "GBD point estimate"
label var upper "GBD upper uncertainty bound"
label var lower "GBD lower uncertainty bound"

save "`output_dta'", replace

tab cause_std measure_std
tab cause_std sex_std
summ val upper lower

log close

