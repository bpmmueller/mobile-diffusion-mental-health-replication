* Social media, smartphones, and mental health
* DID_013: threshold-75 G2012 male and both-sex primary outcomes
* Created: 2026-06-19
*
* Scope:
* - Follow-up to DID_010 through DID_012.
* - Threshold: first year of two consecutive years with mobile subscriptions >= 75.
* - Target cohort: G2012.
* - Outcomes: depression and anxiety prevalence.
* - Sex groups: male and both sexes combined.
* - Age groups: 25-29, 30-34, 35-39.
* - Window: biennial 2000-2019 panel.
* - Compares the full sample with a sample that jointly excludes Iran,
*   Sudan, and Zimbabwe.
*
* This script writes audit outputs for the user to run locally in Stata.
* It does not interpret results.

version 17
clear all
set more off
set linesize 255
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/42_did_threshold75_g2012_male_both_primary.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"
local threshold 75
local target_cohort 2012
local age_levels 25_29 30_34 35_39
local primary_outcomes depression anxiety
local sex_levels male both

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
* 2. Prepare biennial primary-outcome panel
*******************************************************

use "`panel_dta'", clear

keep if inlist(cause_std, "depression", "anxiety")
keep if measure_std == "prevalence"
keep if metric_std == "percent"
keep if inlist(sex_std, "male", "both")
keep if inlist(age_std, "25_29", "30_34", "35_39")
keep if inrange(year, 2000, 2019)
drop if missing(iso3) | missing(year)

merge m:1 iso3 using "`treatment_timing'", keep(match) nogen

gen double outcome_pp = val * 100
label var outcome_pp "GBD primary outcome prevalence, percentage points"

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
    by(cause_std sex_std iso3 canonical_country clean_cohort_era age_std period_start period_end)

gen byte complete_pair = n_outcome_years == 2 & n_gdp_years == 2

encode iso3, gen(country_id)
label var country_id "Country/entity numeric id from ISO3"

gen byte sample_did = complete_pair == 1 & mixed_transition_period == 0 & ///
    !missing(outcome_pp, ln_gdp_pc_ppp_2021, country_id, period_start, g_persist_period)
label var sample_did "DID_013 threshold-75 biennial primary outcome sample"

gen byte pre_for_g = sample_did == 1 & period_start == g_persist_period - 2 ///
    & g_persist_period > 0 & g_persist_period < .
gen byte post_at_g = sample_did == 1 & period_start == g_persist_period ///
    & g_persist_period > 0 & g_persist_period < .
bysort cause_std sex_std age_std iso3: egen has_pre_g = max(pre_for_g)
bysort cause_std sex_std age_std iso3: egen has_post_g = max(post_at_g)
gen byte first_att_support = has_pre_g == 1 & has_post_g == 1 ///
    & g_persist_period == `target_cohort'

gen byte context_risk_drop = inlist(iso3, "IRN", "SDN", "ZWE")
label var context_risk_drop "Iran, Sudan, or Zimbabwe"

gen str40 context_flag = ""
replace context_flag = "large_country" if iso3 == "CHN"
replace context_flag = "joint_drop_context_risk" if context_risk_drop == 1

gen str120 context_note = ""
replace context_note = "Large country; check influence separately." if iso3 == "CHN"
replace context_note = "Joint context-risk exclusion country: Iran, Sudan, or Zimbabwe." ///
    if context_risk_drop == 1

compress

tempfile did_base
save "`did_base'", replace

*******************************************************
* 3. G2012 country support list
*******************************************************

use "`did_base'", clear
keep if sample_did == 1
keep if g_persist_period == `target_cohort'
egen byte country_age_tag = tag(cause_std sex_std age_std country_id)
keep if country_age_tag == 1

gen byte retained_after_joint_drop = context_risk_drop == 0

keep cause_std sex_std age_std age_start age_end iso3 canonical_country ///
    first_persist_year g_persist_period first_treat_second_year has_pre_g ///
    has_post_g first_att_support context_risk_drop retained_after_joint_drop ///
    context_flag context_note

sort cause_std sex_std age_start context_risk_drop first_att_support canonical_country

export delimited using "$regression_exports/did_013_t75_g2012_male_both_primary_country_support.csv", replace
export delimited using "$tables/did_013_t75_g2012_male_both_primary_country_support.csv", replace

*******************************************************
* 4. Estimate G2012 group effects
*******************************************************

tempname results
tempfile results_dta

postfile `results' ///
    str30 outcome ///
    str12 sex ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str24 sample_variant ///
    str32 excluded_iso3 ///
    int target_cohort ///
    int n_sample_countries ///
    int n_target_countries ///
    int n_eff_target_countries ///
    double beta ///
    double se ///
    double p ///
    double ci95_low ///
    double ci95_high ///
    int csdid_return_code ///
    int group_return_code ///
    using "`results_dta'", replace

foreach outcome of local primary_outcomes {
    foreach sex of local sex_levels {
        foreach age of local age_levels {

            foreach variant in full_sample drop_context_risk {

                preserve
                    use "`did_base'", clear
                    keep if cause_std == "`outcome'"
                    keep if sex_std == "`sex'"
                    keep if age_std == "`age'"

                    local sample_if "sample_did == 1"
                    local variant_name "full_sample"
                    local excluded_iso3 "none"

                    if "`variant'" == "drop_context_risk" {
                        local sample_if "sample_did == 1 & context_risk_drop == 0"
                        local variant_name "drop_IRN_SDN_ZWE"
                        local excluded_iso3 "IRN SDN ZWE"
                    }

                    quietly summarize age_start if `sample_if', meanonly
                    local age_start_val = r(min)
                    quietly summarize age_end if `sample_if', meanonly
                    local age_end_val = r(max)

                    isid country_id period_start
                    egen byte sample_country_tag = tag(country_id) if `sample_if'
                    egen byte target_country_tag = tag(country_id) if `sample_if' ///
                        & g_persist_period == `target_cohort'
                    egen byte eff_country_tag = tag(country_id) if `sample_if' ///
                        & g_persist_period == `target_cohort' & first_att_support == 1

                    quietly count if sample_country_tag == 1
                    local n_sample = r(N)
                    quietly count if target_country_tag == 1
                    local n_target = r(N)
                    quietly count if eff_country_tag == 1
                    local n_eff = r(N)

                    local csdid_rc = .
                    local group_rc = .
                    local j_target = .

                    capture noisily csdid outcome_pp ln_gdp_pc_ppp_2021 if `sample_if', ///
                        ivar(country_id) time(period_start) gvar(g_persist_period) ///
                        notyet method(dripw)
                    local csdid_rc = _rc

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
                        post `results' ///
                            ("`outcome'") ///
                            ("`sex'") ///
                            ("`age'") ///
                            (`age_start_val') ///
                            (`age_end_val') ///
                            ("`variant_name'") ///
                            ("`excluded_iso3'") ///
                            (`target_cohort') ///
                            (`n_sample') ///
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
                        post `results' ///
                            ("`outcome'") ///
                            ("`sex'") ///
                            ("`age'") ///
                            (`age_start_val') ///
                            (`age_end_val') ///
                            ("`variant_name'") ///
                            ("`excluded_iso3'") ///
                            (`target_cohort') ///
                            (`n_sample') ///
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
    }
}

postclose `results'

*******************************************************
* 5. Export long comparison and compact summary
*******************************************************

use "`results_dta'", clear
sort outcome sex age_start sample_variant

export delimited using "$regression_exports/did_013_t75_g2012_male_both_primary_comparison_long.csv", replace
export delimited using "$tables/did_013_t75_g2012_male_both_primary_comparison_long.csv", replace

tempfile full_sample

preserve
    keep if sample_variant == "full_sample"
    rename beta full_beta
    rename se full_se
    rename p full_p
    rename ci95_low full_ci95_low
    rename ci95_high full_ci95_high
    rename n_sample_countries full_n_sample_countries
    rename n_target_countries full_n_target_countries
    rename n_eff_target_countries full_n_eff_target_countries
    keep outcome sex age_group age_start age_end target_cohort full_beta full_se full_p ///
        full_ci95_low full_ci95_high full_n_sample_countries ///
        full_n_target_countries full_n_eff_target_countries
    save "`full_sample'", replace
restore

keep if sample_variant == "drop_IRN_SDN_ZWE"
rename beta drop_beta
rename se drop_se
rename p drop_p
rename ci95_low drop_ci95_low
rename ci95_high drop_ci95_high
rename n_sample_countries drop_n_sample_countries
rename n_target_countries drop_n_target_countries
rename n_eff_target_countries drop_n_eff_target_countries

keep outcome sex age_group age_start age_end target_cohort drop_beta drop_se drop_p ///
    drop_ci95_low drop_ci95_high drop_n_sample_countries ///
    drop_n_target_countries drop_n_eff_target_countries

merge 1:1 outcome sex age_group age_start age_end target_cohort using "`full_sample'", keep(match) nogen

gen double delta_beta = drop_beta - full_beta
gen double abs_delta_beta = abs(delta_beta)
gen double pct_change_beta = 100 * delta_beta / full_beta if full_beta != 0 & full_beta < .
gen byte full_sig10 = full_p < 0.10 if full_p < .
gen byte full_sig05 = full_p < 0.05 if full_p < .
gen byte drop_sig10 = drop_p < 0.10 if drop_p < .
gen byte drop_sig05 = drop_p < 0.05 if drop_p < .
gen byte sign_flip = sign(drop_beta) != sign(full_beta) if drop_beta < . & full_beta < .

order outcome sex age_group age_start age_end target_cohort ///
    full_beta full_se full_p full_sig10 full_sig05 ///
    drop_beta drop_se drop_p drop_sig10 drop_sig05 ///
    delta_beta abs_delta_beta pct_change_beta sign_flip ///
    full_n_sample_countries drop_n_sample_countries ///
    full_n_target_countries drop_n_target_countries ///
    full_n_eff_target_countries drop_n_eff_target_countries

sort outcome sex age_start

export delimited using "$regression_exports/did_013_t75_g2012_male_both_primary_comparison_summary.csv", replace
export delimited using "$tables/did_013_t75_g2012_male_both_primary_comparison_summary.csv", replace

di as result "DID_013 threshold-75 G2012 male and both-sex primary outcome check complete. Review outputs in:"
di as result "  $tables/did_013_t75_g2012_male_both_primary_country_support.csv"
di as result "  $tables/did_013_t75_g2012_male_both_primary_comparison_long.csv"
di as result "  $tables/did_013_t75_g2012_male_both_primary_comparison_summary.csv"

log close


