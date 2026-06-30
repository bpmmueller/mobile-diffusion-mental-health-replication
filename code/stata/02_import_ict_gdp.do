* Social media, smartphones, and mental health
* Import clean ICT and GDP CSV files and save Stata datasets
* Created: 2026-06-16

version 17
clear all
set more off
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/02_import_ict_gdp.log", replace text

local ict_csv "$data_derived/ict_exposure_clean.csv"
local ict_dta "$data_derived/ict_exposure_clean.dta"
local gdp_csv "$data_derived/gdp_clean.csv"
local gdp_dta "$data_derived/gdp_clean.dta"

capture confirm file "`ict_csv'"
if _rc {
    di as error "Clean ICT CSV not found: `ict_csv'"
    exit 601
}

import delimited using "`ict_csv'", clear varnames(1) encoding("utf-8")
destring has_iso3 year fixed_tel_subs_per100 fixed_broadband_subs_per100 ///
    mobile_cell_subs_per100 internet_users_pct, replace force
compress

label var country_raw "Source country/entity label"
label var iso3 "Source ISO3 code"
label var has_iso3 "Has valid three-letter ISO3 code"
label var country_key "ASCII-normalized country key"
label var year "Calendar year"
label var fixed_tel_subs_per100 "Fixed telephone subscriptions per 100 people"
label var fixed_broadband_subs_per100 "Fixed broadband subscriptions per 100 people"
label var mobile_cell_subs_per100 "Mobile cellular subscriptions per 100 people"
label var internet_users_pct "Individuals using Internet (% population)"

save "`ict_dta'", replace

capture confirm file "`gdp_csv'"
if _rc {
    di as error "Clean GDP CSV not found: `gdp_csv'"
    exit 601
}

import delimited using "`gdp_csv'", clear varnames(1) encoding("utf-8")
destring has_iso3 year gdp_pc_ppp_2021 ln_gdp_pc_ppp_2021, replace force
compress

label var country_raw "Source country/entity label"
label var iso3 "Source ISO3 code"
label var has_iso3 "Has valid three-letter ISO3 code"
label var country_key "ASCII-normalized country key"
label var year "Calendar year"
label var gdp_pc_ppp_2021 "GDP per capita PPP, constant 2021 international dollars"
label var ln_gdp_pc_ppp_2021 "Log GDP per capita PPP, constant 2021 international dollars"

save "`gdp_dta'", replace

log close


