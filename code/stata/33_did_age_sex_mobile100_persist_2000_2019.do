* Social media, smartphones, and mental health
* DID_004: age-sex staggered DiD scan, persistent mobile threshold 100
* Created: 2026-06-17
*
* Scope:
* - Estimator: Callaway and Sant'Anna csdid.
* - Treatment: first year of two consecutive years with mobile subscriptions >= 100.
* - Window: 2000-2019.
* - Outcomes: depression and anxiety prevalence.
* - Cells: all available age groups and sex groups.
* - Control: log GDP per capita PPP, constant 2021 international dollars.
*
* This script writes compact scan outputs for the user to run locally in Stata.
* It does not interpret results.

version 17
clear all
set more off
set linesize 255
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/33_did_age_sex_mobile100_persist_2000_2019.log", replace text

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
bysort iso3: egen first_m100_persist = min(persist_year_tmp)

bysort iso3 (year): keep if _n == 1
keep iso3 canonical_country first_m100_persist

gen int g_m100_persist = first_m100_persist
replace g_m100_persist = 0 if missing(first_m100_persist) | first_m100_persist > 2019
replace g_m100_persist = . if first_m100_persist <= 2000

gen str28 treatment_status = "treated_2001_2019"
replace treatment_status = "never_or_after_2019" if g_m100_persist == 0
replace treatment_status = "no_preperiod_le_2000" if missing(g_m100_persist)

tempfile treatment_timing
save "`treatment_timing'", replace

*******************************************************
* 2. Prepare primary-outcome age-sex panel
*******************************************************

use "`panel_dta'", clear

keep if inlist(cause_std, "depression", "anxiety")
keep if measure_std == "prevalence"
keep if metric_std == "percent"
keep if inrange(year, 2000, 2019)
drop if missing(iso3) | missing(year)

merge m:1 iso3 using "`treatment_timing'", keep(match) nogen

gen double outcome_pp = val * 100
label var outcome_pp "GBD outcome, percentage points"

encode iso3, gen(country_id)
label var country_id "Country/entity numeric id from ISO3"

gen byte sample_did = !missing(outcome_pp, ln_gdp_pc_ppp_2021, country_id, year, g_m100_persist)
label var sample_did "DID_004 analysis sample"

gen str12 cohort_bin = ""
replace cohort_bin = "never" if g_m100_persist == 0
replace cohort_bin = "2001_2004" if inrange(g_m100_persist, 2001, 2004)
replace cohort_bin = "2005_2009" if inrange(g_m100_persist, 2005, 2009)
replace cohort_bin = "2010_2012" if inrange(g_m100_persist, 2010, 2012)
replace cohort_bin = "2013_2019" if inrange(g_m100_persist, 2013, 2019)
replace cohort_bin = "no_preperiod" if missing(g_m100_persist)

compress

tempfile did_base
save "`did_base'", replace

levelsof age_std, local(age_levels)
levelsof sex_std, local(sex_levels)

*******************************************************
* 3. Initialize result files
*******************************************************

tempname compact event group samples
tempfile compact_dta event_dta group_dta samples_dta

postfile `samples' ///
    str100 spec_id ///
    str30 outcome ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str12 sex ///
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
    int n_cohort_2001_2004 ///
    int n_cohort_2005_2009 ///
    int n_cohort_2010_2012 ///
    int n_cohort_2013_2019 ///
    int csdid_return_code ///
    using "`samples_dta'", replace

postfile `compact' ///
    str100 spec_id ///
    str30 outcome ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str12 sex ///
    int analysis_obs ///
    int analysis_countries ///
    int n_treated_countries ///
    int n_never_or_after_2019 ///
    double att_beta ///
    double att_se ///
    double att_p ///
    double att_ci95_low ///
    double att_ci95_high ///
    double pre_avg_beta ///
    double pre_avg_se ///
    double pre_avg_p ///
    double post_avg_beta ///
    double post_avg_se ///
    double post_avg_p ///
    double pretrend_chi2 ///
    double pretrend_df ///
    double pretrend_p ///
    double group_avg_beta ///
    double group_avg_se ///
    double group_avg_p ///
    int csdid_return_code ///
    int simple_return_code ///
    int event_return_code ///
    int pretrend_return_code ///
    int group_return_code ///
    using "`compact_dta'", replace

postfile `event' ///
    str100 spec_id ///
    str30 outcome ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str12 sex ///
    str40 effect_label ///
    int event_time ///
    double beta ///
    double se ///
    double p_value ///
    double ci95_low ///
    double ci95_high ///
    using "`event_dta'", replace

postfile `group' ///
    str100 spec_id ///
    str30 outcome ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str12 sex ///
    str40 effect_label ///
    int cohort_year ///
    double beta ///
    double se ///
    double p_value ///
    double ci95_low ///
    double ci95_high ///
    using "`group_dta'", replace

*******************************************************
* 4. Run csdid across outcome-age-sex cells
*******************************************************

local outcomes depression anxiety

foreach outcome of local outcomes {
    foreach age of local age_levels {
        foreach sex of local sex_levels {

            local spec_id "DID_004_`outcome'_`age'_`sex'_m100p_2000_2019"

            di as text "------------------------------------------------------------"
            di as text "Running `spec_id'"

            preserve
                use "`did_base'", clear
                keep if cause_std == "`outcome'"
                keep if age_std == "`age'"
                keep if sex_std == "`sex'"

                quietly count
                local candidate_obs = r(N)

                if `candidate_obs' == 0 {
                    restore
                    continue
                }

                quietly summarize age_start, meanonly
                local age_start_val = r(min)
                quietly summarize age_end, meanonly
                local age_end_val = r(max)

                isid country_id year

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

                quietly count if sample_country_tag == 1 & cohort_bin == "2001_2004"
                local n_cohort_2001_2004 = r(N)

                quietly count if sample_country_tag == 1 & cohort_bin == "2005_2009"
                local n_cohort_2005_2009 = r(N)

                quietly count if sample_country_tag == 1 & cohort_bin == "2010_2012"
                local n_cohort_2010_2012 = r(N)

                quietly count if sample_country_tag == 1 & cohort_bin == "2013_2019"
                local n_cohort_2013_2019 = r(N)

                local csdid_rc = .
                local simple_rc = .
                local event_rc = .
                local pretrend_rc = .
                local group_rc = .

                local att_beta = .
                local att_se = .
                local att_p = .
                local att_ci95_low = .
                local att_ci95_high = .

                local pre_avg_beta = .
                local pre_avg_se = .
                local pre_avg_p = .
                local post_avg_beta = .
                local post_avg_se = .
                local post_avg_p = .

                local pretrend_chi2 = .
                local pretrend_df = .
                local pretrend_p = .

                local group_avg_beta = .
                local group_avg_se = .
                local group_avg_p = .

                capture noisily csdid outcome_pp ln_gdp_pc_ppp_2021 if sample_did == 1, ///
                    ivar(country_id) time(year) gvar(g_m100_persist) ///
                    notyet method(dripw)
                local csdid_rc = _rc

                if `csdid_rc' == 0 {

                    capture noisily estat simple
                    local simple_rc = _rc
                    if `simple_rc' == 0 {
                        matrix M_att = r(table)
                        local att_beta = M_att[1, 1]
                        local att_se = M_att[2, 1]
                        local att_p = M_att[4, 1]
                        local att_ci95_low = M_att[5, 1]
                        local att_ci95_high = M_att[6, 1]
                    }

                    capture noisily estat event, window(-5 5)
                    local event_rc = _rc
                    if `event_rc' == 0 {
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

                            if "`effect_label'" == "Pre_avg" {
                                local pre_avg_beta = M_event[1, `j']
                                local pre_avg_se = M_event[2, `j']
                                local pre_avg_p = M_event[4, `j']
                            }
                            if "`effect_label'" == "Post_avg" {
                                local post_avg_beta = M_event[1, `j']
                                local post_avg_se = M_event[2, `j']
                                local post_avg_p = M_event[4, `j']
                            }

                            post `event' ///
                                ("`spec_id'") ///
                                ("`outcome'") ///
                                ("`age'") ///
                                (`age_start_val') ///
                                (`age_end_val') ///
                                ("`sex'") ///
                                ("`effect_label'") ///
                                (`event_time') ///
                                (M_event[1, `j']) ///
                                (M_event[2, `j']) ///
                                (M_event[4, `j']) ///
                                (M_event[5, `j']) ///
                                (M_event[6, `j'])
                        }
                    }

                    capture noisily estat pretrend, window(-5 -1)
                    local pretrend_rc = _rc
                    if `pretrend_rc' == 0 {
                        local pretrend_chi2 = r(chi2)
                        local pretrend_df = r(df)
                        local pretrend_p = r(pchi2)
                    }

                    capture noisily estat group
                    local group_rc = _rc
                    if `group_rc' == 0 {
                        matrix M_group = r(table)
                        local group_cols : colnames M_group
                        forvalues j = 1/`=colsof(M_group)' {
                            local effect_label : word `j' of `group_cols'
                            local cohort_year = .
                            if "`effect_label'" == "GAverage" {
                                local group_avg_beta = M_group[1, `j']
                                local group_avg_se = M_group[2, `j']
                                local group_avg_p = M_group[4, `j']
                            }
                            else {
                                local cohort_text = subinstr("`effect_label'", "G", "", .)
                                local cohort_text = subinstr("`cohort_text'", "g", "", .)
                                local cohort_year = real("`cohort_text'")
                            }

                            post `group' ///
                                ("`spec_id'") ///
                                ("`outcome'") ///
                                ("`age'") ///
                                (`age_start_val') ///
                                (`age_end_val') ///
                                ("`sex'") ///
                                ("`effect_label'") ///
                                (`cohort_year') ///
                                (M_group[1, `j']) ///
                                (M_group[2, `j']) ///
                                (M_group[4, `j']) ///
                                (M_group[5, `j']) ///
                                (M_group[6, `j'])
                        }
                    }
                }

                post `samples' ///
                    ("`spec_id'") ///
                    ("`outcome'") ///
                    ("`age'") ///
                    (`age_start_val') ///
                    (`age_end_val') ///
                    ("`sex'") ///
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
                    (`n_cohort_2001_2004') ///
                    (`n_cohort_2005_2009') ///
                    (`n_cohort_2010_2012') ///
                    (`n_cohort_2013_2019') ///
                    (`csdid_rc')

                post `compact' ///
                    ("`spec_id'") ///
                    ("`outcome'") ///
                    ("`age'") ///
                    (`age_start_val') ///
                    (`age_end_val') ///
                    ("`sex'") ///
                    (`analysis_obs') ///
                    (`analysis_countries') ///
                    (`n_treated_countries') ///
                    (`n_never_or_after_2019') ///
                    (`att_beta') ///
                    (`att_se') ///
                    (`att_p') ///
                    (`att_ci95_low') ///
                    (`att_ci95_high') ///
                    (`pre_avg_beta') ///
                    (`pre_avg_se') ///
                    (`pre_avg_p') ///
                    (`post_avg_beta') ///
                    (`post_avg_se') ///
                    (`post_avg_p') ///
                    (`pretrend_chi2') ///
                    (`pretrend_df') ///
                    (`pretrend_p') ///
                    (`group_avg_beta') ///
                    (`group_avg_se') ///
                    (`group_avg_p') ///
                    (`csdid_rc') ///
                    (`simple_rc') ///
                    (`event_rc') ///
                    (`pretrend_rc') ///
                    (`group_rc')

            restore
        }
    }
}

postclose `samples'
postclose `compact'
postclose `event'
postclose `group'

*******************************************************
* 5. Export result datasets
*******************************************************

use "`samples_dta'", clear
sort outcome age_start age_group sex
export delimited using "$regression_exports/did_004_age_sex_mobile100_persist_2000_2019_samples.csv", replace
export delimited using "$tables/did_004_age_sex_mobile100_persist_2000_2019_samples.csv", replace

use "`compact_dta'", clear
sort outcome age_start age_group sex
export delimited using "$regression_exports/did_004_age_sex_mobile100_persist_2000_2019_compact.csv", replace
export delimited using "$tables/did_004_age_sex_mobile100_persist_2000_2019_compact.csv", replace

use "`event_dta'", clear
sort outcome age_start age_group sex event_time effect_label
export delimited using "$regression_exports/did_004_age_sex_mobile100_persist_2000_2019_event.csv", replace
export delimited using "$tables/did_004_age_sex_mobile100_persist_2000_2019_event.csv", replace

use "`group_dta'", clear
sort outcome age_start age_group sex cohort_year effect_label
export delimited using "$regression_exports/did_004_age_sex_mobile100_persist_2000_2019_group.csv", replace
export delimited using "$tables/did_004_age_sex_mobile100_persist_2000_2019_group.csv", replace

di as result "DID_004 age-sex staggered DiD scan complete. Review outputs in:"
di as result "  $tables/did_004_age_sex_mobile100_persist_2000_2019_compact.csv"
di as result "  $tables/did_004_age_sex_mobile100_persist_2000_2019_event.csv"
di as result "  $tables/did_004_age_sex_mobile100_persist_2000_2019_group.csv"
di as result "  $tables/did_004_age_sex_mobile100_persist_2000_2019_samples.csv"

log close

