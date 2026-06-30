* Social media, smartphones, and mental health
* Import country crosswalk and merged long analysis panel CSV files
* Created: 2026-06-16

version 17
clear all
set more off
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/03_import_analysis_panel.log", replace text

local crosswalk_csv "$data_derived/country_crosswalk_gbd_ict_gdp.csv"
local crosswalk_dta "$data_derived/country_crosswalk_gbd_ict_gdp.dta"
local panel_csv "$data_analysis/analysis_panel_long.csv"
local panel_dta "$data_analysis/analysis_panel_long.dta"

capture confirm file "`crosswalk_csv'"
if _rc {
    di as error "Country crosswalk CSV not found: `crosswalk_csv'"
    exit 601
}

import delimited using "`crosswalk_csv'", clear varnames(1) encoding("utf-8")
destring gbd_rows has_ict_country has_gdp_country, replace force
compress

label var gbd_location_key "GBD location key"
label var gbd_location_raw_examples "GBD source location labels"
label var iso3 "Harmonized ISO3 code"
label var canonical_country "Canonical country/entity name"
label var country_data_status "Country availability in ICT/GDP sources"
label var country_match_method "Country harmonization method"

save "`crosswalk_dta'", replace

capture confirm file "`panel_csv'"
if _rc {
    di as error "Analysis panel CSV not found: `panel_csv'"
    exit 601
}

import delimited using "`panel_csv'", clear varnames(1) encoding("utf-8")
destring year age_start age_end val upper lower has_ict_country has_gdp_country ///
    fixed_tel_subs_per100 fixed_broadband_subs_per100 mobile_cell_subs_per100 ///
    internet_users_pct ict_year_in_source gdp_pc_ppp_2021 ln_gdp_pc_ppp_2021 ///
    gdp_year_in_source, replace force
compress

label var iso3 "Harmonized ISO3 code"
label var canonical_country "Canonical country/entity name"
label var gbd_location_key "Original GBD location key"
label var gbd_location_raw "Original GBD location label"
label var year "Calendar year"
label var val "GBD point estimate"
label var upper "GBD upper uncertainty bound"
label var lower "GBD lower uncertainty bound"
label var mobile_cell_subs_per100 "Mobile cellular subscriptions per 100 people"
label var internet_users_pct "Individuals using Internet (% population)"
label var fixed_broadband_subs_per100 "Fixed broadband subscriptions per 100 people"
label var fixed_tel_subs_per100 "Fixed telephone subscriptions per 100 people"
label var gdp_pc_ppp_2021 "GDP per capita PPP, constant 2021 international dollars"
label var ln_gdp_pc_ppp_2021 "Log GDP per capita PPP, constant 2021 international dollars"
label var ict_year_in_source "ICT row matched for ISO3-year"
label var gdp_year_in_source "GDP row matched for ISO3-year"

save "`panel_dta'", replace

log close

