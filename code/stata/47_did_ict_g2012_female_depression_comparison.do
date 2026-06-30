* Social media, smartphones, and mental health
* DID_018: ICT exposure-specificity check for G2012 female depression
* Created: 2026-06-20
*
* Scope:
* - Compares G2012 female-depression effects across mobile, internet,
*   and fixed-broadband treatment clocks.
* - Outcome: depression prevalence, female ages 25-29, 30-34, 35-39.
* - Window: biennial 2000-2019 panel.
* - Treatment clocks: mobile >= 75, internet >= 50, broadband >= 5,
*   broadband >= 10, each defined by two consecutive years at/above threshold.
*
* This script writes tables for the user to run locally in Stata.
* It does not interpret results.

version 17
clear all
set more off
set linesize 255
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/47_did_ict_g2012_female_depression_comparison.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"
local target_cohort 2012
local min_year 2000
local max_year 2019
local age_levels 25_29 30_34 35_39
local design_list mobile75 internet50 broadband5 broadband10

local mobile75_sort 1
local mobile75_exposure "mobile"
local mobile75_var "mobile_cell_subs_per100"
local mobile75_label "Mobile cellular subscriptions per 100 people"
local mobile75_threshold 75
local mobile75_design_label "Mobile >= 75"

local internet50_sort 2
local internet50_exposure "internet"
local internet50_var "internet_users_pct"
local internet50_label "Individuals using Internet (% population)"
local internet50_threshold 50
local internet50_design_label "Internet users >= 50%"

local broadband5_sort 3
local broadband5_exposure "broadband"
local broadband5_var "fixed_broadband_subs_per100"
local broadband5_label "Fixed broadband subscriptions per 100 people"
local broadband5_threshold 5
local broadband5_design_label "Fixed broadband >= 5"

local broadband10_sort 4
local broadband10_exposure "broadband"
local broadband10_var "fixed_broadband_subs_per100"
local broadband10_label "Fixed broadband subscriptions per 100 people"
local broadband10_threshold 10
local broadband10_design_label "Fixed broadband >= 10"

capture confirm file "`panel_dta'"
if _rc {
    di as error "Analysis panel Stata file not found: `panel_dta'"
    di as error "Run code/stata/03_import_analysis_panel.do first, or rebuild the analysis panel."
    exit 601
}

di as text "DID_018: ICT exposure-specificity check for G2012 female depression"
di as text "Started: $S_DATE $S_TIME"

*******************************************************
* 1. Prepare unique country-year ICT exposure panel
*******************************************************

use "`panel_dta'", clear

keep iso3 canonical_country year mobile_cell_subs_per100 internet_users_pct ///
    fixed_broadband_subs_per100
drop if missing(iso3) | missing(year)
bysort iso3 year: keep if _n == 1
sort iso3 year

tempfile country_year_base did_base_all
save "`country_year_base'", replace

*******************************************************
* 2. Build outcome panels for each exposure clock
*******************************************************

local first_design 1

foreach design of local design_list {

    local design_sort "``design'_sort'"
    local exposure "``design'_exposure'"
    local exposure_var "``design'_var'"
    local exposure_label "``design'_label'"
    local threshold "``design'_threshold'"
    local design_label "``design'_design_label'"

    di as text "Preparing design=`design', exposure=`exposure_var', threshold=`threshold'"

    use "`country_year_base'", clear

    capture confirm variable `exposure_var'
    if _rc {
        di as error "Variable not found for design `design': `exposure_var'"
        exit 111
    }

    gen double exposure_value = `exposure_var'
    gen byte above_threshold = exposure_value >= `threshold' if !missing(exposure_value)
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

    gen str32 timing_status = "treated_clean_period"
    replace timing_status = "never_or_no_clean_post" if g_persist_period == 0
    replace timing_status = "no_clean_preperiod" if missing(g_persist_period)

    gen str24 design_id = "`design'"
    gen int design_sort = `design_sort'
    gen str16 exposure = "`exposure'"
    gen str32 exposure_var = "`exposure_var'"
    gen str80 exposure_label = "`exposure_label'"
    gen double threshold = `threshold'
    gen str12 threshold_label = string(`threshold', "%9.0g")
    gen str40 design_label = "`design_label'"

    tempfile timing_`design'
    save "`timing_`design''", replace

    use "`panel_dta'", clear
    keep if cause_std == "depression"
    keep if measure_std == "prevalence"
    keep if metric_std == "percent"
    keep if sex_std == "female"
    keep if inlist(age_std, "25_29", "30_34", "35_39")
    keep if inrange(year, `min_year', `max_year')
    drop if missing(iso3) | missing(year)

    merge m:1 iso3 using "`timing_`design''", keep(match) nogen

    gen double outcome_pp = val * 100
    label var outcome_pp "GBD depression prevalence, percentage points"

    gen int period_start = 2000 + 2 * floor((year - 2000) / 2)
    gen int period_end = period_start + 1
    keep if period_start >= 2000 & period_end <= 2019

    gen byte mixed_transition_period = ///
        !missing(drop_transition_period) & period_start == drop_transition_period

    collapse ///
        (mean) outcome_pp ln_gdp_pc_ppp_2021 age_start age_end ///
        (count) n_outcome_years=outcome_pp ///
                n_gdp_years=ln_gdp_pc_ppp_2021 ///
        (max) mixed_transition_period first_treat_second_year ///
        (firstnm) first_persist_year g_persist_period, ///
        by(design_id design_sort design_label exposure exposure_var exposure_label ///
            threshold threshold_label age_std iso3 canonical_country timing_status ///
            period_start period_end)

    gen byte complete_pair = n_outcome_years == 2 & n_gdp_years == 2

    gen byte sample_did = complete_pair == 1 & mixed_transition_period == 0 & ///
        !missing(outcome_pp, ln_gdp_pc_ppp_2021, period_start, g_persist_period)
    label var sample_did "DID_018 biennial female depression sample"

    gen byte pre_for_g = sample_did == 1 & period_start == g_persist_period - 2 ///
        & g_persist_period > 0 & g_persist_period < .
    gen byte post_at_g = sample_did == 1 & period_start == g_persist_period ///
        & g_persist_period > 0 & g_persist_period < .
    bysort design_id age_std iso3: egen has_pre_g = max(pre_for_g)
    bysort design_id age_std iso3: egen has_post_g = max(post_at_g)
    gen byte first_att_support = has_pre_g == 1 & has_post_g == 1 ///
        & g_persist_period == `target_cohort'

    compress

    if `first_design' == 1 {
        save "`did_base_all'", replace
        local first_design 0
    }
    else {
        append using "`did_base_all'"
        sort design_sort age_start iso3 period_start
        save "`did_base_all'", replace
    }
}

use "`did_base_all'", clear
encode iso3, gen(country_id)
label var country_id "Country/entity numeric id from ISO3"
sort design_sort age_start iso3 period_start
save "`did_base_all'", replace

*******************************************************
* 3. Export G2012 country support list
*******************************************************

use "`did_base_all'", clear
keep if sample_did == 1
keep if g_persist_period == `target_cohort'
egen byte country_age_tag = tag(design_id age_std country_id)
keep if country_age_tag == 1

keep design_id design_sort design_label exposure exposure_var exposure_label ///
    threshold threshold_label age_std age_start age_end iso3 canonical_country ///
    first_persist_year g_persist_period first_treat_second_year has_pre_g ///
    has_post_g first_att_support timing_status

sort design_sort age_start first_att_support canonical_country

export delimited using "$regression_exports/did_018_ict_g2012_female_depression_country_support.csv", replace
export delimited using "$tables/did_018_ict_g2012_female_depression_country_support.csv", replace

*******************************************************
* 4. Estimate G2012 group effects and ATT(g,t) paths
*******************************************************

tempname results event_post
tempfile results_dta event_dta

postfile `results' ///
    str24 design_id ///
    int design_sort ///
    str40 design_label ///
    str16 exposure ///
    str32 exposure_var ///
    double threshold ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    int target_cohort ///
    int analysis_obs ///
    int analysis_countries ///
    int treated_countries ///
    int target_countries ///
    int effective_target_countries ///
    double group_beta ///
    double group_se ///
    double group_p ///
    double group_ci95_low ///
    double group_ci95_high ///
    int csdid_return_code ///
    int group_return_code ///
    int attgt_return_code ///
    using "`results_dta'", replace

postfile `event_post' ///
    str24 design_id ///
    int design_sort ///
    str40 design_label ///
    str16 exposure ///
    str32 exposure_var ///
    double threshold ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    int target_cohort ///
    int calendar_period ///
    int event_time ///
    double beta ///
    double se ///
    double ci95_low ///
    double ci95_high ///
    double p ///
    using "`event_dta'", replace

foreach design of local design_list {
    foreach age of local age_levels {

        use "`did_base_all'", clear
        keep if design_id == "`design'"
        keep if age_std == "`age'"
        keep if sample_did == 1

        local design_sort_val "``design'_sort'"
        local design_label_val "``design'_design_label'"
        local exposure_val "``design'_exposure'"
        local exposure_var_val "``design'_var'"
        local threshold_val "``design'_threshold'"

        quietly count
        local analysis_obs = r(N)

        quietly summarize age_start, meanonly
        local age_start_val = r(min)
        quietly summarize age_end, meanonly
        local age_end_val = r(max)

        isid country_id period_start
        egen byte sample_country_tag = tag(country_id)
        egen byte treated_country_tag = tag(country_id) if g_persist_period > 0 & g_persist_period < .
        egen byte target_country_tag = tag(country_id) if g_persist_period == `target_cohort'
        egen byte effective_target_tag = tag(country_id) if ///
            g_persist_period == `target_cohort' & first_att_support == 1

        quietly count if sample_country_tag == 1
        local analysis_countries = r(N)
        quietly count if treated_country_tag == 1
        local treated_countries = r(N)
        quietly count if target_country_tag == 1
        local target_countries = r(N)
        quietly count if effective_target_tag == 1
        local effective_target_countries = r(N)

        local csdid_rc = .
        local group_rc = .
        local attgt_rc = .
        local group_beta = .
        local group_se = .
        local group_p = .
        local group_ci95_low = .
        local group_ci95_high = .

        if `analysis_countries' >= 10 & `effective_target_countries' >= 2 {
            capture noisily csdid outcome_pp ln_gdp_pc_ppp_2021, ///
                ivar(country_id) time(period_start) gvar(g_persist_period) ///
                notyet method(dripw)
            local csdid_rc = _rc

            if `csdid_rc' == 0 {
                capture noisily estat group
                local group_rc = _rc

                if `group_rc' == 0 {
                    matrix M_group = r(table)
                    local group_cols : colnames M_group

                    forvalues j = 1/`=colsof(M_group)' {
                        local effect_label : word `j' of `group_cols'
                        if lower("`effect_label'") == "g`target_cohort'" {
                            local group_beta = M_group[1, `j']
                            local group_se = M_group[2, `j']
                            local group_p = M_group[4, `j']
                            local group_ci95_low = M_group[5, `j']
                            local group_ci95_high = M_group[6, `j']
                        }
                    }
                }

                capture noisily estat attgt
                local attgt_rc = _rc

                if `attgt_rc' == 0 {
                    matrix M_attgt = r(table)'
                    local attgt_eqs : coleq r(b)
                    matrix roweq M_attgt = `attgt_eqs'
                    local attgt_n_est_rows = rowsof(M_attgt) / 2
                    matrix M_attgt = M_attgt[1..`attgt_n_est_rows', ....]

                    local row_eqs : roweq M_attgt
                    local row_names : rownames M_attgt
                    local tlevs "`e(tlev)'"
                    local selected_index = 0

                    forvalues r = 1/`=rowsof(M_attgt)' {
                        local this_eq : word `r' of `row_eqs'
                        local this_row : word `r' of `row_names'

                        if "`this_eq'" == "g`target_cohort'" {
                            local selected_index = `selected_index' + 1
                            local calendar_text = subinstr("`this_row'", "t", "", .)
                            local calendar_period = real("`calendar_text'")

                            if missing(`calendar_period') {
                                local calendar_period : word `selected_index' of `tlevs'
                            }

                            local event_time = `calendar_period' - `target_cohort'
                            local beta = M_attgt[`r', 1]
                            local se = M_attgt[`r', 2]
                            local p_value = M_attgt[`r', 4]
                            local ci95_low = M_attgt[`r', 5]
                            local ci95_high = M_attgt[`r', 6]

                            post `event_post' ///
                                ("`design'") ///
                                (`design_sort_val') ///
                                ("`design_label_val'") ///
                                ("`exposure_val'") ///
                                ("`exposure_var_val'") ///
                                (`threshold_val') ///
                                ("`age'") ///
                                (`age_start_val') ///
                                (`age_end_val') ///
                                (`target_cohort') ///
                                (`calendar_period') ///
                                (`event_time') ///
                                (`beta') ///
                                (`se') ///
                                (`ci95_low') ///
                                (`ci95_high') ///
                                (`p_value')
                        }
                    }
                }
            }
        }

        post `results' ///
            ("`design'") ///
            (`design_sort_val') ///
            ("`design_label_val'") ///
            ("`exposure_val'") ///
            ("`exposure_var_val'") ///
            (`threshold_val') ///
            ("`age'") ///
            (`age_start_val') ///
            (`age_end_val') ///
            (`target_cohort') ///
            (`analysis_obs') ///
            (`analysis_countries') ///
            (`treated_countries') ///
            (`target_countries') ///
            (`effective_target_countries') ///
            (`group_beta') ///
            (`group_se') ///
            (`group_p') ///
            (`group_ci95_low') ///
            (`group_ci95_high') ///
            (`csdid_rc') ///
            (`group_rc') ///
            (`attgt_rc')
    }
}

postclose `results'
postclose `event_post'

*******************************************************
* 5. Export results
*******************************************************

use "`results_dta'", clear
gen byte sig10 = group_p < 0.10 if group_p < .
gen byte sig05 = group_p < 0.05 if group_p < .
gen byte sig01 = group_p < 0.01 if group_p < .
sort age_start design_sort

save "$regression_exports/did_018_ict_g2012_female_depression_comparison.dta", replace
export delimited using "$regression_exports/did_018_ict_g2012_female_depression_comparison.csv", replace
export delimited using "$tables/did_018_ict_g2012_female_depression_comparison.csv", replace

use "`event_dta'", clear
sort age_start design_sort calendar_period

save "$regression_exports/did_018_ict_g2012_female_depression_event_path.dta", replace
export delimited using "$regression_exports/did_018_ict_g2012_female_depression_event_path.csv", replace
export delimited using "$tables/did_018_ict_g2012_female_depression_event_path.csv", replace

di as result "DID_018 ICT G2012 female-depression comparison complete. Review outputs in:"
di as result "  $tables/did_018_ict_g2012_female_depression_country_support.csv"
di as result "  $tables/did_018_ict_g2012_female_depression_comparison.csv"
di as result "  $tables/did_018_ict_g2012_female_depression_event_path.csv"

log close

