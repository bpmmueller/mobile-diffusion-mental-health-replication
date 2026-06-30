* Social media, smartphones, and mental health
* DID_001: treatment timing audit for mobile-subscription thresholds
* Created: 2026-06-17
*
* Scope:
* - Builds country-level treatment timing from mobile cellular subscriptions.
* - Candidate thresholds: 50, 75, 100 subscriptions per 100 people.
* - Candidate rules: one-year crossing and two-year persistence.
* - Audit windows: 2000-2019 and 2005-2019.
* - No treatment effects are estimated in this script.

version 17
clear all
set more off
set linesize 255
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/30_did_treatment_timing_audit.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"

capture confirm file "`panel_dta'"
if _rc {
    di as error "Analysis panel Stata file not found: `panel_dta'"
    di as error "Run code/stata/03_import_analysis_panel.do first, or rebuild the analysis panel."
    exit 601
}

use "`panel_dta'", clear

* Collapse the long outcome panel to one country-year exposure row.
keep iso3 canonical_country year mobile_cell_subs_per100 ln_gdp_pc_ppp_2021
drop if missing(iso3) | missing(year)
bysort iso3 year: keep if _n == 1
sort iso3 year

tempfile country_year_base country_timing_all cohort_counts window_support event_support
save "`country_year_base'", replace

* Initialize country-level timing table.
clear
set obs 0
gen str12 treatment_rule = ""
gen int threshold = .
gen str3 iso3 = ""
gen str80 canonical_country = ""
gen int first_treat_year = .
gen int first_mobile_year = .
gen int last_mobile_year = .
gen double mobile_2000 = .
gen double mobile_2005 = .
gen double mobile_2019 = .
gen double max_mobile_2019 = .
gen byte treated_by_2019 = .
save "`country_timing_all'", replace

foreach threshold in 50 75 100 {

    use "`country_year_base'", clear
    sort iso3 year

    gen byte above_threshold = mobile_cell_subs_per100 >= `threshold' if !missing(mobile_cell_subs_per100)
    replace above_threshold = 0 if missing(above_threshold)

    bysort iso3 (year): gen byte persist2_start = ///
        above_threshold == 1 & above_threshold[_n + 1] == 1 & year[_n + 1] == year + 1
    replace persist2_start = 0 if missing(persist2_start)

    gen int cross_year_tmp = year if above_threshold == 1
    gen int persist_year_tmp = year if persist2_start == 1
    gen int mobile_year_tmp = year if !missing(mobile_cell_subs_per100)

    gen double mobile_2000_tmp = mobile_cell_subs_per100 if year == 2000
    gen double mobile_2005_tmp = mobile_cell_subs_per100 if year == 2005
    gen double mobile_2019_tmp = mobile_cell_subs_per100 if year == 2019
    gen double mobile_thru_2019_tmp = mobile_cell_subs_per100 if year <= 2019

    bysort iso3: egen first_cross_year = min(cross_year_tmp)
    bysort iso3: egen first_persist_year = min(persist_year_tmp)
    bysort iso3: egen first_mobile_year = min(mobile_year_tmp)
    bysort iso3: egen last_mobile_year = max(mobile_year_tmp)
    bysort iso3: egen mobile_2000 = max(mobile_2000_tmp)
    bysort iso3: egen mobile_2005 = max(mobile_2005_tmp)
    bysort iso3: egen mobile_2019 = max(mobile_2019_tmp)
    bysort iso3: egen max_mobile_2019 = max(mobile_thru_2019_tmp)

    bysort iso3 (year): keep if _n == 1
    keep iso3 canonical_country first_cross_year first_persist_year ///
        first_mobile_year last_mobile_year mobile_2000 mobile_2005 mobile_2019 max_mobile_2019

    expand 2
    bysort iso3: gen byte rule_id = _n
    gen str12 treatment_rule = cond(rule_id == 1, "cross_1yr", "persist_2yr")
    gen int threshold = `threshold'
    gen int first_treat_year = first_cross_year
    replace first_treat_year = first_persist_year if treatment_rule == "persist_2yr"
    gen byte treated_by_2019 = !missing(first_treat_year) & first_treat_year <= 2019

    keep treatment_rule threshold iso3 canonical_country first_treat_year ///
        first_mobile_year last_mobile_year mobile_2000 mobile_2005 mobile_2019 ///
        max_mobile_2019 treated_by_2019
    order treatment_rule threshold iso3 canonical_country first_treat_year ///
        first_mobile_year last_mobile_year mobile_2000 mobile_2005 mobile_2019 ///
        max_mobile_2019 treated_by_2019

    append using "`country_timing_all'"
    sort treatment_rule threshold iso3
    save "`country_timing_all'", replace
}

use "`country_timing_all'", clear
sort treatment_rule threshold first_treat_year iso3
export delimited using "$regression_exports/did_001_mobile_threshold_country_timing.csv", replace
export delimited using "$tables/did_001_mobile_threshold_country_timing.csv", replace
save "$regression_exports/did_001_mobile_threshold_country_timing.dta", replace

* Cohort counts by first treatment year.
use "`country_timing_all'", clear
gen str24 cohort_status = "treated_by_2019"
replace cohort_status = "never_treated_by_2019" if missing(first_treat_year) | first_treat_year > 2019
gen byte one_country = 1
collapse (sum) n_countries = one_country, by(treatment_rule threshold cohort_status first_treat_year)
sort treatment_rule threshold cohort_status first_treat_year
save "`cohort_counts'", replace
export delimited using "$regression_exports/did_001_mobile_threshold_cohort_counts.csv", replace
export delimited using "$tables/did_001_mobile_threshold_cohort_counts.csv", replace

* Window-level support.
use "`country_timing_all'", clear
expand 2
bysort treatment_rule threshold iso3: gen byte window_id = _n
gen str20 window = cond(window_id == 1, "era_2000_2019", "era_2005_2019")
gen int year_min = cond(window_id == 1, 2000, 2005)
gen int year_max = 2019

gen byte already_treated_before_window = !missing(first_treat_year) & first_treat_year < year_min
gen byte treated_in_window = !missing(first_treat_year) & inrange(first_treat_year, year_min, year_max)
gen byte treated_after_window = !missing(first_treat_year) & first_treat_year > year_max
gen byte never_treated_by_window_end = missing(first_treat_year) | first_treat_year > year_max
gen byte not_yet_at_window_start = missing(first_treat_year) | first_treat_year >= year_min
gen byte treated_with_3pre = treated_in_window == 1 & first_treat_year - year_min >= 3
gen byte treated_with_5pre = treated_in_window == 1 & first_treat_year - year_min >= 5
gen byte treated_with_3post = treated_in_window == 1 & year_max - first_treat_year >= 3
gen byte treated_with_5post = treated_in_window == 1 & year_max - first_treat_year >= 5
gen byte treated_with_3pre_3post = treated_with_3pre == 1 & treated_with_3post == 1
gen byte treated_with_5pre_5post = treated_with_5pre == 1 & treated_with_5post == 1
gen byte one_country = 1

collapse ///
    (sum) n_countries = one_country ///
    (sum) n_already_treated_before_window = already_treated_before_window ///
          n_treated_in_window = treated_in_window ///
          n_treated_after_window = treated_after_window ///
          n_never_treated_by_window_end = never_treated_by_window_end ///
          n_not_yet_at_window_start = not_yet_at_window_start ///
          n_treated_with_3pre = treated_with_3pre ///
          n_treated_with_5pre = treated_with_5pre ///
          n_treated_with_3post = treated_with_3post ///
          n_treated_with_5post = treated_with_5post ///
          n_treated_with_3pre_3post = treated_with_3pre_3post ///
          n_treated_with_5pre_5post = treated_with_5pre_5post, ///
    by(treatment_rule threshold window year_min year_max)

sort treatment_rule threshold window
save "`window_support'", replace
export delimited using "$regression_exports/did_001_mobile_threshold_window_support.csv", replace
export delimited using "$tables/did_001_mobile_threshold_window_support.csv", replace

* Event-time support among cohorts first treated within the audit window.
clear
set obs 0
gen str12 treatment_rule = ""
gen int threshold = .
gen str20 window = ""
gen int year_min = .
gen int year_max = .
gen int event_time = .
gen int n_country_years = .
gen int n_countries = .
gen int n_usable_country_years = .
save "`event_support'", replace

foreach threshold in 50 75 100 {
    foreach rule in cross_1yr persist_2yr {

        preserve
            use "`country_timing_all'", clear
            keep if threshold == `threshold' & treatment_rule == "`rule'"
            keep iso3 first_treat_year
            tempfile timing_subset
            save "`timing_subset'", replace
        restore

        foreach window in era_2000_2019 era_2005_2019 {
            if "`window'" == "era_2000_2019" {
                local ymin = 2000
                local ymax = 2019
            }
            else if "`window'" == "era_2005_2019" {
                local ymin = 2005
                local ymax = 2019
            }

            use "`country_year_base'", clear
            merge m:1 iso3 using "`timing_subset'", keep(match) nogen
            keep if inrange(year, `ymin', `ymax')
            keep if !missing(first_treat_year)
            keep if inrange(first_treat_year, `ymin', `ymax')

            count
            if r(N) == 0 {
                clear
                set obs 1
                gen str12 treatment_rule = "`rule'"
                gen int threshold = `threshold'
                gen str20 window = "`window'"
                gen int year_min = `ymin'
                gen int year_max = `ymax'
                gen int event_time = .
                gen int n_country_years = 0
                gen int n_countries = 0
                gen int n_usable_country_years = 0
                append using "`event_support'"
                sort treatment_rule threshold window event_time
                save "`event_support'", replace
                continue
            }

            gen int event_time = year - first_treat_year
            keep if inrange(event_time, -10, 10)

            gen byte usable_country_year = !missing(mobile_cell_subs_per100, ln_gdp_pc_ppp_2021)
            bysort event_time iso3: gen byte country_tag = _n == 1

            collapse ///
                (count) n_country_years = year ///
                (sum) n_countries = country_tag ///
                      n_usable_country_years = usable_country_year, ///
                by(event_time)

            gen str12 treatment_rule = "`rule'"
            gen int threshold = `threshold'
            gen str20 window = "`window'"
            gen int year_min = `ymin'
            gen int year_max = `ymax'

            order treatment_rule threshold window year_min year_max event_time ///
                n_country_years n_countries n_usable_country_years

            append using "`event_support'"
            sort treatment_rule threshold window event_time
            save "`event_support'", replace
        }
    }
}

use "`event_support'", clear
sort treatment_rule threshold window event_time
export delimited using "$regression_exports/did_001_mobile_threshold_event_time_support.csv", replace
export delimited using "$tables/did_001_mobile_threshold_event_time_support.csv", replace

di as result "DID_001 treatment timing audit complete. Review outputs in:"
di as result "  $tables/did_001_mobile_threshold_country_timing.csv"
di as result "  $tables/did_001_mobile_threshold_cohort_counts.csv"
di as result "  $tables/did_001_mobile_threshold_window_support.csv"
di as result "  $tables/did_001_mobile_threshold_event_time_support.csv"

log close

