* Social media, smartphones, and mental health
* DID_002: staggered DiD/event study, persistent mobile threshold 100
* Created: 2026-06-17
*
* Scope:
* - Estimator: Callaway and Sant'Anna csdid.
* - Treatment: first year of two consecutive years with mobile subscriptions >= 100.
* - Window: 2005-2019.
* - Outcomes: depression, anxiety, schizophrenia, and unintentional injuries prevalence.
* - Benchmark sample: all ages, both sexes.
* - Control: log GDP per capita PPP, constant 2021 international dollars.
*
* This script writes code outputs for the user to run locally in Stata.
* It does not interpret results.

version 17
clear all
set more off
set linesize 255
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/31_did_staggered_mobile100_persist.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"

capture confirm file "`panel_dta'"
if _rc {
    di as error "Analysis panel Stata file not found: `panel_dta'"
    di as error "Run code/stata/03_import_analysis_panel.do first, or rebuild the analysis panel."
    exit 601
}

*******************************************************
* 1. Build country-level treatment timing
*******************************************************

use "`panel_dta'", clear

keep iso3 canonical_country year mobile_cell_subs_per100 ln_gdp_pc_ppp_2021
drop if missing(iso3) | missing(year)
bysort iso3 year: keep if _n == 1
sort iso3 year

gen byte above_mobile100 = mobile_cell_subs_per100 >= 100 if !missing(mobile_cell_subs_per100)
replace above_mobile100 = 0 if missing(above_mobile100)

bysort iso3 (year): gen byte mobile100_persist_start = ///
    above_mobile100 == 1 & above_mobile100[_n + 1] == 1 & year[_n + 1] == year + 1
replace mobile100_persist_start = 0 if missing(mobile100_persist_start)

gen int persist_year_tmp = year if mobile100_persist_start == 1
gen int mobile_year_tmp = year if !missing(mobile_cell_subs_per100)
gen double mobile_2005_tmp = mobile_cell_subs_per100 if year == 2005
gen double mobile_2019_tmp = mobile_cell_subs_per100 if year == 2019
gen double max_mobile_2019_tmp = mobile_cell_subs_per100 if year <= 2019

bysort iso3: egen first_m100_persist = min(persist_year_tmp)
bysort iso3: egen first_mobile_year = min(mobile_year_tmp)
bysort iso3: egen last_mobile_year = max(mobile_year_tmp)
bysort iso3: egen mobile_2005 = max(mobile_2005_tmp)
bysort iso3: egen mobile_2019 = max(mobile_2019_tmp)
bysort iso3: egen max_mobile_2019 = max(max_mobile_2019_tmp)

bysort iso3 (year): keep if _n == 1
keep iso3 canonical_country first_m100_persist first_mobile_year ///
    last_mobile_year mobile_2005 mobile_2019 max_mobile_2019

gen int g_m100_persist = first_m100_persist
replace g_m100_persist = 0 if missing(first_m100_persist) | first_m100_persist > 2019
replace g_m100_persist = . if first_m100_persist <= 2005

gen str28 treatment_status = "treated_2006_2019"
replace treatment_status = "never_or_after_2019" if g_m100_persist == 0
replace treatment_status = "no_preperiod_le_2005" if missing(g_m100_persist)

label var first_m100_persist "First persistent year mobile subscriptions >= 100"
label var g_m100_persist "Treatment cohort: persistent mobile subscriptions >= 100"

tempfile treatment_timing
save "`treatment_timing'", replace

export delimited using "$regression_exports/did_002_mobile100_persist_country_timing.csv", replace
export delimited using "$tables/did_002_mobile100_persist_country_timing.csv", replace

*******************************************************
* 2. Prepare outcome panel
*******************************************************

use "`panel_dta'", clear

keep if inlist(cause_std, "depression", "anxiety", "schizophrenia", "unintentional_injuries")
keep if measure_std == "prevalence"
keep if metric_std == "percent"
keep if age_std == "all_ages"
keep if sex_std == "both"
keep if inrange(year, 2005, 2019)
drop if missing(iso3) | missing(year)

merge m:1 iso3 using "`treatment_timing'", keep(match) nogen

gen double outcome_pp = val * 100
label var outcome_pp "GBD outcome, percentage points"

encode iso3, gen(country_id)
label var country_id "Country/entity numeric id from ISO3"

gen byte sample_did = !missing(outcome_pp, ln_gdp_pc_ppp_2021, country_id, year, g_m100_persist)
label var sample_did "DID_002 analysis sample"

gen str12 cohort_bin = ""
replace cohort_bin = "never" if g_m100_persist == 0
replace cohort_bin = "2006_2009" if inrange(g_m100_persist, 2006, 2009)
replace cohort_bin = "2010_2012" if inrange(g_m100_persist, 2010, 2012)
replace cohort_bin = "2013_2019" if inrange(g_m100_persist, 2013, 2019)
replace cohort_bin = "no_preperiod" if missing(g_m100_persist)

compress

tempfile did_base
save "`did_base'", replace

*******************************************************
* 3. Initialize result files
*******************************************************

tempname samples att event pretrend group cohort_bins
tempfile samples_dta att_dta event_dta pretrend_dta group_dta cohort_bins_dta

postfile `samples' ///
    str80 spec_id ///
    str30 outcome ///
    str20 measure ///
    str20 age_group ///
    str12 sex ///
    str20 window ///
    int year_min ///
    int year_max ///
    int candidate_obs ///
    int candidate_countries ///
    int missing_outcome_obs ///
    int missing_gdp_obs ///
    int missing_treatment_obs ///
    int analysis_obs ///
    int analysis_countries ///
    int n_treated_countries ///
    int n_never_or_after_2019 ///
    int n_no_preperiod_countries ///
    int n_cohort_2006_2009 ///
    int n_cohort_2010_2012 ///
    int n_cohort_2013_2019 ///
    int csdid_return_code ///
    using "`samples_dta'", replace

postfile `att' ///
    str80 spec_id ///
    str30 outcome ///
    str20 result_type ///
    str40 effect_label ///
    double beta ///
    double se ///
    double p_value ///
    double ci95_low ///
    double ci95_high ///
    using "`att_dta'", replace

postfile `event' ///
    str80 spec_id ///
    str30 outcome ///
    str20 result_type ///
    str40 effect_label ///
    int event_time ///
    double beta ///
    double se ///
    double p_value ///
    double ci95_low ///
    double ci95_high ///
    using "`event_dta'", replace

postfile `pretrend' ///
    str80 spec_id ///
    str30 outcome ///
    int lead_min ///
    int lead_max ///
    double chi2 ///
    double df ///
    double p_value ///
    int return_code ///
    using "`pretrend_dta'", replace

postfile `group' ///
    str80 spec_id ///
    str30 outcome ///
    str20 result_type ///
    str40 effect_label ///
    int cohort_year ///
    double beta ///
    double se ///
    double p_value ///
    double ci95_low ///
    double ci95_high ///
    using "`group_dta'", replace

postfile `cohort_bins' ///
    str80 spec_id ///
    str30 outcome ///
    str12 cohort_bin ///
    int n_countries ///
    using "`cohort_bins_dta'", replace

*******************************************************
* 4. Run csdid by outcome
*******************************************************

local outcomes depression anxiety schizophrenia unintentional_injuries

foreach outcome of local outcomes {

    local spec_id "DID_002_`outcome'_m100_persist_2005_2019"

    di as text "------------------------------------------------------------"
    di as text "Running `spec_id'"

    preserve
        use "`did_base'", clear
        keep if cause_std == "`outcome'"

        isid country_id year

        quietly count
        local candidate_obs = r(N)

        egen byte candidate_country_tag = tag(country_id)
        quietly count if candidate_country_tag == 1
        local candidate_countries = r(N)

        quietly count if missing(outcome_pp)
        local missing_outcome_obs = r(N)

        quietly count if missing(ln_gdp_pc_ppp_2021)
        local missing_gdp_obs = r(N)

        quietly count if missing(g_m100_persist)
        local missing_treatment_obs = r(N)

        egen byte sample_country_tag = tag(country_id) if sample_did == 1
        quietly count if sample_did == 1
        local analysis_obs = r(N)

        quietly count if sample_country_tag == 1
        local analysis_countries = r(N)

        quietly count if sample_country_tag == 1 & g_m100_persist > 0
        local n_treated_countries = r(N)

        quietly count if sample_country_tag == 1 & g_m100_persist == 0
        local n_never_or_after_2019 = r(N)

        quietly count if candidate_country_tag == 1 & missing(g_m100_persist)
        local n_no_preperiod_countries = r(N)

        quietly count if sample_country_tag == 1 & cohort_bin == "2006_2009"
        local n_cohort_2006_2009 = r(N)

        quietly count if sample_country_tag == 1 & cohort_bin == "2010_2012"
        local n_cohort_2010_2012 = r(N)

        quietly count if sample_country_tag == 1 & cohort_bin == "2013_2019"
        local n_cohort_2013_2019 = r(N)

        foreach bin in never 2006_2009 2010_2012 2013_2019 no_preperiod {
            quietly count if candidate_country_tag == 1 & cohort_bin == "`bin'"
            local n_bin = r(N)
            post `cohort_bins' ("`spec_id'") ("`outcome'") ("`bin'") (`n_bin')
        }

        capture noisily csdid outcome_pp ln_gdp_pc_ppp_2021 if sample_did == 1, ///
            ivar(country_id) time(year) gvar(g_m100_persist) ///
            notyet method(dripw)
        local csdid_rc = _rc

        post `samples' ///
            ("`spec_id'") ///
            ("`outcome'") ///
            ("prevalence") ///
            ("all_ages") ///
            ("both") ///
            ("era_2005_2019") ///
            (2005) ///
            (2019) ///
            (`candidate_obs') ///
            (`candidate_countries') ///
            (`missing_outcome_obs') ///
            (`missing_gdp_obs') ///
            (`missing_treatment_obs') ///
            (`analysis_obs') ///
            (`analysis_countries') ///
            (`n_treated_countries') ///
            (`n_never_or_after_2019') ///
            (`n_no_preperiod_countries') ///
            (`n_cohort_2006_2009') ///
            (`n_cohort_2010_2012') ///
            (`n_cohort_2013_2019') ///
            (`csdid_rc')

        if `csdid_rc' != 0 {
            di as error "csdid failed for `spec_id' with return code `csdid_rc'. Continuing to next outcome."
            restore
            continue
        }

        * Aggregate ATT.
        capture noisily estat simple
        if _rc == 0 {
            matrix M_att = r(table)
            local att_cols : colnames M_att
            forvalues j = 1/`=colsof(M_att)' {
                local effect_label : word `j' of `att_cols'
                post `att' ///
                    ("`spec_id'") ///
                    ("`outcome'") ///
                    ("simple") ///
                    ("`effect_label'") ///
                    (M_att[1, `j']) ///
                    (M_att[2, `j']) ///
                    (M_att[4, `j']) ///
                    (M_att[5, `j']) ///
                    (M_att[6, `j'])
            }
        }
        else {
            di as error "estat simple failed for `spec_id' with return code " _rc
        }

        * Dynamic event-study effects.
        capture noisily estat event, window(-5 5)
        if _rc == 0 {
            matrix M_event = r(table)
            local event_cols : colnames M_event
            forvalues j = 1/`=colsof(M_event)' {
                local effect_label : word `j' of `event_cols'
                local event_time = .
                local effect_lower = lower("`effect_label'")
                if substr("`effect_lower'", 1, 2) == "tm" {
                    local event_time = -real(substr("`effect_label'", 3, .))
                }
                else if substr("`effect_lower'", 1, 2) == "tp" {
                    local event_time = real(substr("`effect_label'", 3, .))
                }
                post `event' ///
                    ("`spec_id'") ///
                    ("`outcome'") ///
                    ("event") ///
                    ("`effect_label'") ///
                    (`event_time') ///
                    (M_event[1, `j']) ///
                    (M_event[2, `j']) ///
                    (M_event[4, `j']) ///
                    (M_event[5, `j']) ///
                    (M_event[6, `j'])
            }

            local graph_name "did002_`outcome'"
            if "`outcome'" == "unintentional_injuries" {
                local graph_name "did002_uninj"
            }

            capture noisily csdid_plot, ///
                title("`outcome': persistent mobile threshold 100") ///
                ytitle("ATT on prevalence, percentage points") ///
                xtitle("Years relative to treatment") ///
                yline(0, lpattern(shortdash) lcolor(gs8)) ///
                xline(-1, lpattern(dash) lcolor(gs8)) ///
                name(`graph_name', replace)

            if _rc == 0 {
                graph export "$figures/did_002_event_`outcome'_mobile100_persist.png", replace width(1800)
            }
            else {
                di as text "csdid_plot failed for `spec_id'. Event table was still exported."
            }
        }
        else {
            di as error "estat event failed for `spec_id' with return code " _rc
        }

        * Pretrend test over the headline event-window leads.
        capture noisily estat pretrend, window(-5 -1)
        local pre_rc = _rc
        if `pre_rc' == 0 {
            post `pretrend' ///
                ("`spec_id'") ///
                ("`outcome'") ///
                (-5) ///
                (-1) ///
                (r(chi2)) ///
                (r(df)) ///
                (r(pchi2)) ///
                (`pre_rc')
        }
        else {
            post `pretrend' ///
                ("`spec_id'") ///
                ("`outcome'") ///
                (-5) ///
                (-1) ///
                (.) ///
                (.) ///
                (.) ///
                (`pre_rc')
            di as error "estat pretrend failed for `spec_id' with return code `pre_rc'."
        }

        * Cohort-level ATT by first-treatment year.
        capture noisily estat group
        if _rc == 0 {
            matrix M_group = r(table)
            local group_cols : colnames M_group
            forvalues j = 1/`=colsof(M_group)' {
                local effect_label : word `j' of `group_cols'
                local cohort_text = subinstr("`effect_label'", "G", "", .)
                local cohort_text = subinstr("`cohort_text'", "g", "", .)
                local cohort_year = real("`cohort_text'")
                post `group' ///
                    ("`spec_id'") ///
                    ("`outcome'") ///
                    ("group") ///
                    ("`effect_label'") ///
                    (`cohort_year') ///
                    (M_group[1, `j']) ///
                    (M_group[2, `j']) ///
                    (M_group[4, `j']) ///
                    (M_group[5, `j']) ///
                    (M_group[6, `j'])
            }
        }
        else {
            di as error "estat group failed for `spec_id' with return code " _rc
        }

    restore
}

postclose `samples'
postclose `att'
postclose `event'
postclose `pretrend'
postclose `group'
postclose `cohort_bins'

*******************************************************
* 5. Export result datasets
*******************************************************

use "`samples_dta'", clear
sort outcome
export delimited using "$regression_exports/did_002_mobile100_persist_samples.csv", replace
export delimited using "$tables/did_002_mobile100_persist_samples.csv", replace

use "`att_dta'", clear
sort outcome result_type effect_label
export delimited using "$regression_exports/did_002_mobile100_persist_att.csv", replace
export delimited using "$tables/did_002_mobile100_persist_att.csv", replace

use "`event_dta'", clear
sort outcome event_time effect_label
export delimited using "$regression_exports/did_002_mobile100_persist_event.csv", replace
export delimited using "$tables/did_002_mobile100_persist_event.csv", replace

use "`pretrend_dta'", clear
sort outcome
export delimited using "$regression_exports/did_002_mobile100_persist_pretrend.csv", replace
export delimited using "$tables/did_002_mobile100_persist_pretrend.csv", replace

use "`group_dta'", clear
sort outcome cohort_year effect_label
export delimited using "$regression_exports/did_002_mobile100_persist_group.csv", replace
export delimited using "$tables/did_002_mobile100_persist_group.csv", replace

use "`cohort_bins_dta'", clear
sort outcome cohort_bin
export delimited using "$regression_exports/did_002_mobile100_persist_cohort_bins.csv", replace
export delimited using "$tables/did_002_mobile100_persist_cohort_bins.csv", replace

di as result "DID_002 staggered DiD/event-study script complete. Review outputs in:"
di as result "  $tables/did_002_mobile100_persist_samples.csv"
di as result "  $tables/did_002_mobile100_persist_att.csv"
di as result "  $tables/did_002_mobile100_persist_event.csv"
di as result "  $tables/did_002_mobile100_persist_pretrend.csv"
di as result "  $tables/did_002_mobile100_persist_group.csv"
di as result "  $tables/did_002_mobile100_persist_cohort_bins.csv"

log close

