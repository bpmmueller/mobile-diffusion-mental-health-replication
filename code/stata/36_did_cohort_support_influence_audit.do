* Social media, smartphones, and mental health
* DID_007: cohort support and country influence audit
* Created: 2026-06-19
*
* Scope:
* - Follow-up to DID_006.
* - Lists countries in G2004, G2010, G2016, and G2018.
* - Profiles pre-treatment female depression for ages 20-39.
* - Runs leave-one-country-out checks for late positive cohorts G2016 and G2018.
*
* This script writes audit outputs for the user to run locally in Stata.
* It does not interpret results.

version 17
clear all
set more off
set linesize 255
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/36_did_cohort_support_influence_audit.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"

capture confirm file "`panel_dta'"
if _rc {
    di as error "Analysis panel Stata file not found: `panel_dta'"
    di as error "Run code/stata/03_import_analysis_panel.do first, or rebuild the analysis panel."
    exit 601
}

*******************************************************
* 1. Build country-level annual and biennial treatment timing
*******************************************************

use "`panel_dta'", clear

keep iso3 canonical_country year mobile_cell_subs_per100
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

gen int treat_pair_start = .
replace treat_pair_start = 2000 + 2 * floor((first_m100_persist - 2000) / 2) ///
    if inrange(first_m100_persist, 2000, 2019)

gen byte first_treat_second_year = ///
    inrange(first_m100_persist, 2000, 2019) & first_m100_persist == treat_pair_start + 1

gen int drop_transition_period = .
replace drop_transition_period = treat_pair_start if first_treat_second_year == 1

gen int g_m100_persist_period = .
replace g_m100_persist_period = treat_pair_start if ///
    inrange(first_m100_persist, 2000, 2019) & first_treat_second_year == 0
replace g_m100_persist_period = treat_pair_start + 2 if first_treat_second_year == 1

* Countries with no clean post-treatment two-year period in 2000-2019 are controls.
replace g_m100_persist_period = 0 if missing(first_m100_persist) | first_m100_persist > 2019
replace g_m100_persist_period = 0 if g_m100_persist_period > 2018 & !missing(g_m100_persist_period)

* Exclude countries with no clean pre-treatment two-year period.
replace g_m100_persist_period = . if g_m100_persist_period <= 2000 & g_m100_persist_period != 0
replace g_m100_persist_period = . if inrange(first_m100_persist, 2000, 2001)

gen str32 treatment_status = "treated_clean_period"
replace treatment_status = "never_or_no_clean_post" if g_m100_persist_period == 0
replace treatment_status = "no_clean_preperiod" if missing(g_m100_persist_period)

gen str24 clean_cohort_era = ""
replace clean_cohort_era = "pre_2006" if g_m100_persist_period > 0 & g_m100_persist_period < 2006
replace clean_cohort_era = "transition_2006_2009" if inrange(g_m100_persist_period, 2006, 2008)
replace clean_cohort_era = "early_2010_2013" if inrange(g_m100_persist_period, 2010, 2012)
replace clean_cohort_era = "late_2014_2018" if inrange(g_m100_persist_period, 2014, 2018)
replace clean_cohort_era = "never_or_no_clean_post" if g_m100_persist_period == 0
replace clean_cohort_era = "no_clean_preperiod" if missing(g_m100_persist_period)

tempfile treatment_timing
save "`treatment_timing'", replace

*******************************************************
* 2. Prepare biennial female-depression age 20-39 panel
*******************************************************

use "`panel_dta'", clear

keep if cause_std == "depression"
keep if measure_std == "prevalence"
keep if metric_std == "percent"
keep if sex_std == "female"
keep if inlist(age_std, "20_24", "25_29", "30_34", "35_39")
keep if inrange(year, 2000, 2019)
drop if missing(iso3) | missing(year)

merge m:1 iso3 using "`treatment_timing'", keep(match) nogen

gen double outcome_pp = val * 100
label var outcome_pp "GBD depression prevalence, percentage points"

gen int period_start = 2000 + 2 * floor((year - 2000) / 2)
gen int period_end = period_start + 1
keep if period_start >= 2000 & period_end <= 2019

gen byte mixed_transition_period = ///
    !missing(drop_transition_period) & period_start == drop_transition_period

collapse ///
    (mean) outcome_pp ln_gdp_pc_ppp_2021 mobile_cell_subs_per100 age_start age_end ///
    (count) n_outcome_years=outcome_pp ///
            n_gdp_years=ln_gdp_pc_ppp_2021 ///
            n_mobile_years=mobile_cell_subs_per100 ///
    (max) mixed_transition_period first_treat_second_year ///
    (firstnm) g_m100_persist_period first_m100_persist, ///
    by(iso3 canonical_country clean_cohort_era age_std period_start period_end)

gen byte complete_pair = n_outcome_years == 2 & n_gdp_years == 2

encode iso3, gen(country_id)
label var country_id "Country/entity numeric id from ISO3"

gen byte sample_did = complete_pair == 1 & mixed_transition_period == 0 & ///
    !missing(outcome_pp, ln_gdp_pc_ppp_2021, country_id, period_start, g_m100_persist_period)
label var sample_did "DID_007 biennial female depression sample"

compress

tempfile did_base
save "`did_base'", replace

*******************************************************
* 3. Country support list for key cohorts
*******************************************************

use "`did_base'", clear
keep if age_std == "20_24"
keep if sample_did == 1
egen byte country_tag = tag(country_id)
keep if country_tag == 1
keep if inlist(g_m100_persist_period, 2004, 2010, 2016, 2018)

keep iso3 canonical_country first_m100_persist g_m100_persist_period clean_cohort_era
sort g_m100_persist_period canonical_country

tempfile support_countries
save "`support_countries'", replace

export delimited using "$regression_exports/did_007_cohort_support_countries.csv", replace
export delimited using "$tables/did_007_cohort_support_countries.csv", replace

*******************************************************
* 4. Baseline/pre-treatment profiles for key cohort countries
*******************************************************

use "`did_base'", clear
keep if sample_did == 1
keep if inlist(g_m100_persist_period, 2004, 2010, 2016, 2018)

gen byte pre_all = period_start < g_m100_persist_period
gen byte pre_4yr = period_start >= g_m100_persist_period - 4 & period_start < g_m100_persist_period

gen double y_pre_all = outcome_pp if pre_all == 1
gen double y_pre_4yr = outcome_pp if pre_4yr == 1
gen double gdp_pre_all = ln_gdp_pc_ppp_2021 if pre_all == 1
gen double gdp_pre_4yr = ln_gdp_pc_ppp_2021 if pre_4yr == 1
gen double mobile_pre_all = mobile_cell_subs_per100 if pre_all == 1
gen double mobile_pre_4yr = mobile_cell_subs_per100 if pre_4yr == 1

collapse ///
    (mean) y_pre_all y_pre_4yr gdp_pre_all gdp_pre_4yr mobile_pre_all mobile_pre_4yr ///
    (count) n_pre_all=y_pre_all n_pre_4yr=y_pre_4yr, ///
    by(iso3 canonical_country age_std age_start age_end first_m100_persist g_m100_persist_period clean_cohort_era)

sort g_m100_persist_period canonical_country age_start

export delimited using "$regression_exports/did_007_female_depression_baseline_profile.csv", replace
export delimited using "$tables/did_007_female_depression_baseline_profile.csv", replace

*******************************************************
* 5. Full-sample group effects for key cohorts
*******************************************************

local age_levels 20_24 25_29 30_34 35_39
local key_cohorts 2004 2010 2016 2018
local late_cohorts 2016 2018

tempname fullres loo
tempfile fullres_dta loo_dta

postfile `fullres' ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    int target_cohort ///
    int n_treated_countries ///
    double full_beta ///
    double full_se ///
    double full_p ///
    double full_ci95_low ///
    double full_ci95_high ///
    int csdid_return_code ///
    int group_return_code ///
    using "`fullres_dta'", replace

postfile `loo' ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str8 drop_iso3 ///
    str80 drop_country ///
    int drop_cohort ///
    int target_cohort ///
    int n_treated_countries ///
    double loo_beta ///
    double loo_se ///
    double loo_p ///
    double loo_ci95_low ///
    double loo_ci95_high ///
    int csdid_return_code ///
    int group_return_code ///
    using "`loo_dta'", replace

foreach age of local age_levels {

    preserve
        use "`did_base'", clear
        keep if age_std == "`age'"

        quietly summarize age_start, meanonly
        local age_start_val = r(min)
        quietly summarize age_end, meanonly
        local age_end_val = r(max)

        isid country_id period_start
        egen byte sample_country_tag = tag(country_id) if sample_did == 1

        local csdid_rc = .
        local group_rc = .

        capture noisily csdid outcome_pp ln_gdp_pc_ppp_2021 if sample_did == 1, ///
            ivar(country_id) time(period_start) gvar(g_m100_persist_period) ///
            notyet method(dripw)
        local csdid_rc = _rc

        if `csdid_rc' == 0 {
            capture noisily estat group
            local group_rc = _rc
            if `group_rc' == 0 {
                matrix M_group = r(table)
                local group_cols : colnames M_group
                local K = colsof(M_group)

                foreach g of local key_cohorts {
                    local j_target = .
                    forvalues j = 1/`K' {
                        local effect_label : word `j' of `group_cols'
                        local effect_lower = lower("`effect_label'")
                        if "`effect_lower'" == "g`g'" {
                            local j_target = `j'
                        }
                    }

                    quietly count if sample_country_tag == 1 & g_m100_persist_period == `g'
                    local n_g = r(N)

                    if `j_target' < . {
                        post `fullres' ///
                            ("`age'") ///
                            (`age_start_val') ///
                            (`age_end_val') ///
                            (`g') ///
                            (`n_g') ///
                            (M_group[1, `j_target']) ///
                            (M_group[2, `j_target']) ///
                            (M_group[4, `j_target']) ///
                            (M_group[5, `j_target']) ///
                            (M_group[6, `j_target']) ///
                            (`csdid_rc') ///
                            (`group_rc')
                    }
                    else {
                        post `fullres' ///
                            ("`age'") ///
                            (`age_start_val') ///
                            (`age_end_val') ///
                            (`g') ///
                            (`n_g') ///
                            (.) ///
                            (.) ///
                            (.) ///
                            (.) ///
                            (.) ///
                            (`csdid_rc') ///
                            (`group_rc')
                    }
                }
            }
        }
    restore
}

postclose `fullres'

*******************************************************
* 6. Leave-one-country-out for late positive cohorts
*******************************************************

use "`did_base'", clear
keep if age_std == "20_24"
keep if sample_did == 1
egen byte sample_country_tag = tag(country_id)
levelsof iso3 if sample_country_tag == 1 & inlist(g_m100_persist_period, 2016, 2018), local(drop_iso3s)

foreach age of local age_levels {
    foreach drop_iso3 of local drop_iso3s {

        preserve
            use "`did_base'", clear
            keep if age_std == "`age'"

            quietly summarize age_start, meanonly
            local age_start_val = r(min)
            quietly summarize age_end, meanonly
            local age_end_val = r(max)

            local drop_country ""
            local drop_cohort = .
            quietly count if iso3 == "`drop_iso3'"
            if r(N) > 0 {
                levelsof canonical_country if iso3 == "`drop_iso3'", local(drop_country_level) clean
                local drop_country "`drop_country_level'"
                quietly summarize g_m100_persist_period if iso3 == "`drop_iso3'", meanonly
                local drop_cohort = r(min)
            }

            isid country_id period_start
            egen byte sample_country_tag = tag(country_id) if sample_did == 1 & iso3 != "`drop_iso3'"

            local csdid_rc = .
            local group_rc = .

            capture noisily csdid outcome_pp ln_gdp_pc_ppp_2021 if sample_did == 1 & iso3 != "`drop_iso3'", ///
                ivar(country_id) time(period_start) gvar(g_m100_persist_period) ///
                notyet method(dripw)
            local csdid_rc = _rc

            if `csdid_rc' == 0 {
                capture noisily estat group
                local group_rc = _rc
                if `group_rc' == 0 {
                    matrix M_group = r(table)
                    local group_cols : colnames M_group
                    local K = colsof(M_group)

                    foreach g of local late_cohorts {
                        local j_target = .
                        forvalues j = 1/`K' {
                            local effect_label : word `j' of `group_cols'
                            local effect_lower = lower("`effect_label'")
                            if "`effect_lower'" == "g`g'" {
                                local j_target = `j'
                            }
                        }

                        quietly count if sample_country_tag == 1 & g_m100_persist_period == `g'
                        local n_g = r(N)

                        if `j_target' < . {
                            post `loo' ///
                                ("`age'") ///
                                (`age_start_val') ///
                                (`age_end_val') ///
                                ("`drop_iso3'") ///
                                ("`drop_country'") ///
                                (`drop_cohort') ///
                                (`g') ///
                                (`n_g') ///
                                (M_group[1, `j_target']) ///
                                (M_group[2, `j_target']) ///
                                (M_group[4, `j_target']) ///
                                (M_group[5, `j_target']) ///
                                (M_group[6, `j_target']) ///
                                (`csdid_rc') ///
                                (`group_rc')
                        }
                        else {
                            post `loo' ///
                                ("`age'") ///
                                (`age_start_val') ///
                                (`age_end_val') ///
                                ("`drop_iso3'") ///
                                ("`drop_country'") ///
                                (`drop_cohort') ///
                                (`g') ///
                                (`n_g') ///
                                (.) ///
                                (.) ///
                                (.) ///
                                (.) ///
                                (.) ///
                                (`csdid_rc') ///
                                (`group_rc')
                        }
                    }
                }
            }
        restore
    }
}

postclose `loo'

*******************************************************
* 7. Export full and leave-one-out results
*******************************************************

use "`fullres_dta'", clear
sort age_start target_cohort
export delimited using "$regression_exports/did_007_full_group_effects.csv", replace
export delimited using "$tables/did_007_full_group_effects.csv", replace

tempfile fullres_saved
save "`fullres_saved'", replace

use "`loo_dta'", clear
sort age_start target_cohort drop_cohort drop_country

merge m:1 age_group target_cohort using "`fullres_saved'", keep(match master) nogen

gen double delta_beta = loo_beta - full_beta
gen double abs_delta_beta = abs(delta_beta)
gen byte sig10_loo = loo_p < 0.10 if loo_p < .
gen byte sig05_loo = loo_p < 0.05 if loo_p < .
gen byte sig10_full = full_p < 0.10 if full_p < .
gen byte sig05_full = full_p < 0.05 if full_p < .
gen byte sign_flip = sign(loo_beta) != sign(full_beta) if loo_beta < . & full_beta < .
gen byte own_cohort_drop = drop_cohort == target_cohort if drop_cohort < . & target_cohort < .

order age_group target_cohort drop_iso3 drop_country drop_cohort own_cohort_drop ///
    full_beta full_se full_p loo_beta loo_se loo_p delta_beta abs_delta_beta

tempfile loo_merged
save "`loo_merged'", replace

export delimited using "$regression_exports/did_007_late_leave_one_out.csv", replace
export delimited using "$tables/did_007_late_leave_one_out.csv", replace

*******************************************************
* 8. Summarize influence
*******************************************************

use "`loo_merged'", clear

preserve
    collapse ///
        (count) n_runs=loo_beta ///
        (mean) mean_loo_beta=loo_beta ///
        (min) min_loo_beta=loo_beta ///
        (max) max_loo_beta=loo_beta ///
        (max) max_abs_delta=abs_delta_beta ///
        (sum) n_sig10_loo=sig10_loo ///
              n_sig05_loo=sig05_loo ///
              n_sign_flip=sign_flip, ///
        by(age_group age_start age_end target_cohort own_cohort_drop full_beta full_se full_p)

    tempfile summary_base
    save "`summary_base'", replace
restore

gsort age_group target_cohort own_cohort_drop -abs_delta_beta drop_iso3
by age_group target_cohort own_cohort_drop: keep if _n == 1
keep age_group target_cohort own_cohort_drop drop_iso3 drop_country drop_cohort ///
    loo_beta loo_p delta_beta abs_delta_beta
rename drop_iso3 maxinf_iso3
rename drop_country maxinf_country
rename drop_cohort maxinf_drop_cohort
rename loo_beta maxinf_loo_beta
rename loo_p maxinf_loo_p
rename delta_beta maxinf_delta_beta
rename abs_delta_beta maxinf_abs_delta

merge 1:1 age_group target_cohort own_cohort_drop using "`summary_base'", keep(match) nogen

sort age_start target_cohort own_cohort_drop
export delimited using "$regression_exports/did_007_late_leave_one_out_summary.csv", replace
export delimited using "$tables/did_007_late_leave_one_out_summary.csv", replace

di as result "DID_007 cohort support and influence audit complete. Review outputs in:"
di as result "  $tables/did_007_cohort_support_countries.csv"
di as result "  $tables/did_007_female_depression_baseline_profile.csv"
di as result "  $tables/did_007_full_group_effects.csv"
di as result "  $tables/did_007_late_leave_one_out.csv"
di as result "  $tables/did_007_late_leave_one_out_summary.csv"

log close

