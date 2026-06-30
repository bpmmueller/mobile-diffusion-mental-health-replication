* Social media, smartphones, and mental health
* DID_009: threshold-75 G2012 country influence audit
* Created: 2026-06-19
*
* Scope:
* - Follow-up to DID_008.
* - Threshold: first year of two consecutive years with mobile subscriptions >= 75.
* - Target cohort: G2012.
* - Outcome: female depression prevalence, ages 20-24, 25-29, 30-34, 35-39.
* - Window: biennial 2000-2019 panel.
* - Outputs country support, baseline profiles, full G2012 effects,
*   and leave-one-country-out diagnostics.
*
* This script writes audit outputs for the user to run locally in Stata.
* It does not interpret results.

version 17
clear all
set more off
set linesize 255
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/38_did_threshold75_g2012_influence_audit.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"
local threshold 75
local target_cohort 2012
local age_levels 20_24 25_29 30_34 35_39

capture confirm file "`panel_dta'"
if _rc {
    di as error "Analysis panel Stata file not found: `panel_dta'"
    di as error "Run code/stata/03_import_analysis_panel.do first, or rebuild the analysis panel."
    exit 601
}

*******************************************************
* 1. Build threshold-75 country-level treatment timing
*******************************************************

use "`panel_dta'", clear

keep iso3 canonical_country year mobile_cell_subs_per100
drop if missing(iso3) | missing(year)
bysort iso3 year: keep if _n == 1
sort iso3 year

gen byte above_threshold = mobile_cell_subs_per100 >= `threshold' if !missing(mobile_cell_subs_per100)
replace above_threshold = 0 if missing(above_threshold)

bysort iso3 (year): gen byte persist_start = ///
    above_threshold == 1 & above_threshold[_n + 1] == 1 & year[_n + 1] == year + 1
replace persist_start = 0 if missing(persist_start)

gen int persist_year_tmp = year if persist_start == 1
bysort iso3: egen first_persist_year = min(persist_year_tmp)

bysort iso3 (year): keep if _n == 1
keep iso3 canonical_country first_persist_year

gen int treat_pair_start = .
replace treat_pair_start = 2000 + 2 * floor((first_persist_year - 2000) / 2) ///
    if inrange(first_persist_year, 2000, 2019)

gen byte first_treat_second_year = ///
    inrange(first_persist_year, 2000, 2019) & first_persist_year == treat_pair_start + 1

gen int drop_transition_period = .
replace drop_transition_period = treat_pair_start if first_treat_second_year == 1

gen int g_persist_period = .
replace g_persist_period = treat_pair_start if ///
    inrange(first_persist_year, 2000, 2019) & first_treat_second_year == 0
replace g_persist_period = treat_pair_start + 2 if first_treat_second_year == 1

* Countries with no clean post-treatment two-year period in 2000-2019 are controls.
replace g_persist_period = 0 if missing(first_persist_year) | first_persist_year > 2019
replace g_persist_period = 0 if g_persist_period > 2018 & !missing(g_persist_period)

* Exclude countries with no clean pre-treatment two-year period.
replace g_persist_period = . if g_persist_period <= 2000 & g_persist_period != 0
replace g_persist_period = . if inrange(first_persist_year, 2000, 2001)

gen str32 treatment_status = "treated_clean_period"
replace treatment_status = "never_or_no_clean_post" if g_persist_period == 0
replace treatment_status = "no_clean_preperiod" if missing(g_persist_period)

gen str24 clean_cohort_era = ""
replace clean_cohort_era = "pre_2006" if g_persist_period > 0 & g_persist_period < 2006
replace clean_cohort_era = "transition_2006_2009" if inrange(g_persist_period, 2006, 2008)
replace clean_cohort_era = "early_2010_2013" if inrange(g_persist_period, 2010, 2012)
replace clean_cohort_era = "late_2014_2018" if inrange(g_persist_period, 2014, 2018)
replace clean_cohort_era = "never_or_no_clean_post" if g_persist_period == 0
replace clean_cohort_era = "no_clean_preperiod" if missing(g_persist_period)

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
    (firstnm) g_persist_period first_persist_year, ///
    by(iso3 canonical_country clean_cohort_era age_std period_start period_end)

gen byte complete_pair = n_outcome_years == 2 & n_gdp_years == 2

encode iso3, gen(country_id)
label var country_id "Country/entity numeric id from ISO3"

gen byte sample_did = complete_pair == 1 & mixed_transition_period == 0 & ///
    !missing(outcome_pp, ln_gdp_pc_ppp_2021, country_id, period_start, g_persist_period)
label var sample_did "DID_009 threshold-75 biennial female depression sample"

gen byte pre_for_g = sample_did == 1 & period_start == g_persist_period - 2 ///
    & g_persist_period > 0 & g_persist_period < .
gen byte post_at_g = sample_did == 1 & period_start == g_persist_period ///
    & g_persist_period > 0 & g_persist_period < .
bysort age_std iso3: egen has_pre_g = max(pre_for_g)
bysort age_std iso3: egen has_post_g = max(post_at_g)
gen byte first_att_support = has_pre_g == 1 & has_post_g == 1 ///
    & g_persist_period == `target_cohort'

gen str40 context_flag = ""
replace context_flag = "large_country" if iso3 == "CHN"
replace context_flag = "country_context_risk" if inlist(iso3, "IRN", "SDN", "ZWE")

gen str120 context_note = ""
replace context_note = "Large country; check influence separately." if iso3 == "CHN"
replace context_note = "Country-specific shock or conflict/context risk; interpret carefully." ///
    if inlist(iso3, "IRN", "SDN", "ZWE")

compress

tempfile did_base
save "`did_base'", replace

*******************************************************
* 3. G2012 country support list
*******************************************************

use "`did_base'", clear
keep if sample_did == 1
keep if g_persist_period == `target_cohort'
egen byte country_age_tag = tag(age_std country_id)
keep if country_age_tag == 1

keep age_std age_start age_end iso3 canonical_country first_persist_year ///
    g_persist_period first_treat_second_year has_pre_g has_post_g ///
    first_att_support context_flag context_note

sort age_start first_att_support canonical_country

export delimited using "$regression_exports/did_009_t75_g2012_country_support.csv", replace
export delimited using "$tables/did_009_t75_g2012_country_support.csv", replace

*******************************************************
* 4. Baseline/pre-treatment profiles for G2012 countries
*******************************************************

use "`did_base'", clear
keep if sample_did == 1
keep if g_persist_period == `target_cohort'

gen byte pre_all = period_start < g_persist_period
gen byte pre_4yr = period_start >= g_persist_period - 4 & period_start < g_persist_period

gen double y_pre_all = outcome_pp if pre_all == 1
gen double y_pre_4yr = outcome_pp if pre_4yr == 1
gen double gdp_pre_all = ln_gdp_pc_ppp_2021 if pre_all == 1
gen double gdp_pre_4yr = ln_gdp_pc_ppp_2021 if pre_4yr == 1
gen double mobile_pre_all = mobile_cell_subs_per100 if pre_all == 1
gen double mobile_pre_4yr = mobile_cell_subs_per100 if pre_4yr == 1

collapse ///
    (mean) y_pre_all y_pre_4yr gdp_pre_all gdp_pre_4yr mobile_pre_all mobile_pre_4yr ///
    (count) n_pre_all=y_pre_all n_pre_4yr=y_pre_4yr ///
    (firstnm) first_att_support context_flag context_note, ///
    by(iso3 canonical_country age_std age_start age_end first_persist_year ///
       g_persist_period first_treat_second_year has_pre_g has_post_g)

sort age_start first_att_support canonical_country

export delimited using "$regression_exports/did_009_t75_g2012_baseline_profile.csv", replace
export delimited using "$tables/did_009_t75_g2012_baseline_profile.csv", replace

*******************************************************
* 5. Full-sample G2012 group effects
*******************************************************

tempname fullres loo
tempfile fullres_dta loo_dta

postfile `fullres' ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    int target_cohort ///
    int n_target_countries ///
    int n_eff_target_countries ///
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
    int drop_first_persist_year ///
    byte drop_first_att_support ///
    str40 drop_context_flag ///
    str120 drop_context_note ///
    int target_cohort ///
    int n_target_countries ///
    int n_eff_target_countries ///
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
        egen byte eff_country_tag = tag(country_id) if sample_did == 1 ///
            & g_persist_period == `target_cohort' & first_att_support == 1

        quietly count if sample_country_tag == 1 & g_persist_period == `target_cohort'
        local n_target = r(N)
        quietly count if eff_country_tag == 1
        local n_eff = r(N)

        local csdid_rc = .
        local group_rc = .

        capture noisily csdid outcome_pp ln_gdp_pc_ppp_2021 if sample_did == 1, ///
            ivar(country_id) time(period_start) gvar(g_persist_period) ///
            notyet method(dripw)
        local csdid_rc = _rc

        local j_target = .
        if `csdid_rc' == 0 {
            capture noisily estat group
            local group_rc = _rc
            if `group_rc' == 0 {
                matrix M_group = r(table)
                local group_cols : colnames M_group
                local K = colsof(M_group)

                forvalues j = 1/`K' {
                    local effect_label : word `j' of `group_cols'
                    local effect_lower = lower("`effect_label'")
                    if "`effect_lower'" == "g`target_cohort'" {
                        local j_target = `j'
                    }
                }
            }
        }

        if `j_target' < . {
            post `fullres' ///
                ("`age'") ///
                (`age_start_val') ///
                (`age_end_val') ///
                (`target_cohort') ///
                (`n_target') ///
                (`n_eff') ///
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
                (`target_cohort') ///
                (`n_target') ///
                (`n_eff') ///
                (.) ///
                (.) ///
                (.) ///
                (.) ///
                (.) ///
                (`csdid_rc') ///
                (`group_rc')
        }
    restore
}

postclose `fullres'

*******************************************************
* 6. Leave-one-G2012-country-out diagnostics
*******************************************************

use "`did_base'", clear
keep if age_std == "20_24"
keep if sample_did == 1
egen byte sample_country_tag = tag(country_id)
levelsof iso3 if sample_country_tag == 1 & g_persist_period == `target_cohort', local(drop_iso3s)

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
            local drop_first_year = .
            local drop_eff = .
            local drop_flag ""
            local drop_note ""

            quietly count if iso3 == "`drop_iso3'" & g_persist_period == `target_cohort'
            if r(N) > 0 {
                levelsof canonical_country if iso3 == "`drop_iso3'", local(drop_country_level) clean
                local drop_country "`drop_country_level'"

                quietly summarize first_persist_year if iso3 == "`drop_iso3'", meanonly
                local drop_first_year = r(min)

                quietly summarize first_att_support if iso3 == "`drop_iso3'" & ///
                    g_persist_period == `target_cohort', meanonly
                local drop_eff = r(max)

                capture levelsof context_flag if iso3 == "`drop_iso3'" & context_flag != "", ///
                    local(drop_flag_level) clean
                if _rc == 0 {
                    local drop_flag "`drop_flag_level'"
                }

                capture levelsof context_note if iso3 == "`drop_iso3'" & context_note != "", ///
                    local(drop_note_level) clean
                if _rc == 0 {
                    local drop_note "`drop_note_level'"
                }
            }

            isid country_id period_start
            egen byte sample_country_tag = tag(country_id) if sample_did == 1 & iso3 != "`drop_iso3'"
            egen byte eff_country_tag = tag(country_id) if sample_did == 1 ///
                & iso3 != "`drop_iso3'" & g_persist_period == `target_cohort' ///
                & first_att_support == 1

            quietly count if sample_country_tag == 1 & g_persist_period == `target_cohort'
            local n_target = r(N)
            quietly count if eff_country_tag == 1
            local n_eff = r(N)

            local csdid_rc = .
            local group_rc = .

            capture noisily csdid outcome_pp ln_gdp_pc_ppp_2021 if sample_did == 1 & iso3 != "`drop_iso3'", ///
                ivar(country_id) time(period_start) gvar(g_persist_period) ///
                notyet method(dripw)
            local csdid_rc = _rc

            local j_target = .
            if `csdid_rc' == 0 {
                capture noisily estat group
                local group_rc = _rc
                if `group_rc' == 0 {
                    matrix M_group = r(table)
                    local group_cols : colnames M_group
                    local K = colsof(M_group)

                    forvalues j = 1/`K' {
                        local effect_label : word `j' of `group_cols'
                        local effect_lower = lower("`effect_label'")
                        if "`effect_lower'" == "g`target_cohort'" {
                            local j_target = `j'
                        }
                    }
                }
            }

            if `j_target' < . {
                post `loo' ///
                    ("`age'") ///
                    (`age_start_val') ///
                    (`age_end_val') ///
                    ("`drop_iso3'") ///
                    ("`drop_country'") ///
                    (`drop_first_year') ///
                    (`drop_eff') ///
                    ("`drop_flag'") ///
                    ("`drop_note'") ///
                    (`target_cohort') ///
                    (`n_target') ///
                    (`n_eff') ///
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
                    (`drop_first_year') ///
                    (`drop_eff') ///
                    ("`drop_flag'") ///
                    ("`drop_note'") ///
                    (`target_cohort') ///
                    (`n_target') ///
                    (`n_eff') ///
                    (.) ///
                    (.) ///
                    (.) ///
                    (.) ///
                    (.) ///
                    (`csdid_rc') ///
                    (`group_rc')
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
export delimited using "$regression_exports/did_009_t75_g2012_full_group_effects.csv", replace
export delimited using "$tables/did_009_t75_g2012_full_group_effects.csv", replace

tempfile fullres_saved
save "`fullres_saved'", replace

use "`loo_dta'", clear
sort age_start drop_first_att_support drop_country

merge m:1 age_group target_cohort using "`fullres_saved'", keep(match master) nogen

gen double delta_beta = loo_beta - full_beta
gen double abs_delta_beta = abs(delta_beta)
gen byte sig10_loo = loo_p < 0.10 if loo_p < .
gen byte sig05_loo = loo_p < 0.05 if loo_p < .
gen byte sig10_full = full_p < 0.10 if full_p < .
gen byte sig05_full = full_p < 0.05 if full_p < .
gen byte sign_flip = sign(loo_beta) != sign(full_beta) if loo_beta < . & full_beta < .

order age_group target_cohort drop_iso3 drop_country drop_first_persist_year ///
    drop_first_att_support drop_context_flag full_beta full_se full_p ///
    loo_beta loo_se loo_p delta_beta abs_delta_beta n_target_countries ///
    n_eff_target_countries

tempfile loo_merged
save "`loo_merged'", replace

export delimited using "$regression_exports/did_009_t75_g2012_leave_one_out.csv", replace
export delimited using "$tables/did_009_t75_g2012_leave_one_out.csv", replace

*******************************************************
* 8. Summarize influence
*******************************************************

use "`loo_merged'", clear

preserve
    gen byte one_run = 1
    collapse ///
        (sum) n_runs=one_run ///
              n_sig10_loo=sig10_loo ///
              n_sig05_loo=sig05_loo ///
              n_sign_flip=sign_flip ///
        (mean) mean_loo_beta=loo_beta ///
        (min) min_loo_beta=loo_beta ///
        (max) max_loo_beta=loo_beta ///
        (max) max_abs_delta=abs_delta_beta, ///
        by(age_group age_start age_end target_cohort drop_first_att_support ///
           full_beta full_se full_p)

    tempfile summary_base
    save "`summary_base'", replace
restore

gsort age_group target_cohort drop_first_att_support -abs_delta_beta drop_iso3
by age_group target_cohort drop_first_att_support: keep if _n == 1
keep age_group target_cohort drop_first_att_support drop_iso3 drop_country ///
    drop_first_persist_year drop_context_flag drop_context_note ///
    loo_beta loo_p delta_beta abs_delta_beta
rename drop_iso3 maxinf_iso3
rename drop_country maxinf_country
rename drop_first_persist_year maxinf_first_year
rename drop_context_flag maxinf_context_flag
rename drop_context_note maxinf_context_note
rename loo_beta maxinf_loo_beta
rename loo_p maxinf_loo_p
rename delta_beta maxinf_delta_beta
rename abs_delta_beta maxinf_abs_delta

merge 1:1 age_group target_cohort drop_first_att_support using "`summary_base'", keep(match) nogen

sort age_start target_cohort drop_first_att_support
export delimited using "$regression_exports/did_009_t75_g2012_leave_one_out_summary.csv", replace
export delimited using "$tables/did_009_t75_g2012_leave_one_out_summary.csv", replace

di as result "DID_009 threshold-75 G2012 influence audit complete. Review outputs in:"
di as result "  $tables/did_009_t75_g2012_country_support.csv"
di as result "  $tables/did_009_t75_g2012_baseline_profile.csv"
di as result "  $tables/did_009_t75_g2012_full_group_effects.csv"
di as result "  $tables/did_009_t75_g2012_leave_one_out.csv"
di as result "  $tables/did_009_t75_g2012_leave_one_out_summary.csv"

log close

