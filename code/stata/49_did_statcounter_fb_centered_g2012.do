* Social media, smartphones, and mental health
* DID_020: StatCounter Facebook-centered robustness for mobile75 G2012
* Created: 2026-06-21
*
* Scope:
* - Focused robustness for the focal mobile threshold-75 G2012
*   female-depression result.
* - Splits the effective G2012 treated countries by whether Facebook's
*   StatCounter social-media referral share is >=75 percent at the first
*   observed StatCounter year at or after the country reaches mobile75.
* - Outcome: depression prevalence, female ages 25-29, 30-34, 35-39.
* - Window: biennial 2000-2019 panel.
*
* This script writes tables for the user to run locally in Stata.
* It does not interpret results.

version 17
clear all
set more off
set linesize 255
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/49_did_statcounter_fb_centered_g2012.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"
local sc_sidecar_dta "$data_analysis/analysis_country_year_statcounter.dta"
local threshold 75
local fb_centered_threshold 75
local target_cohort 2012
local min_year 2000
local max_year 2019
local age_levels 25_29 30_34 35_39
local sample_variants all_g2012 g2012_fb_centered g2012_not_fb_centered g2012_fb_centered_no_context

capture confirm file "`panel_dta'"
if _rc {
    di as error "Analysis panel Stata file not found: `panel_dta'"
    di as error "Run code/stata/03_import_analysis_panel.do first, or rebuild the analysis panel."
    exit 601
}

capture confirm file "`sc_sidecar_dta'"
if _rc {
    di as error "StatCounter annual sidecar Stata file not found: `sc_sidecar_dta'"
    di as error "Run code/python/09_merge_statcounter_analysis_panel.py first."
    exit 601
}

di as text "DID_020: StatCounter Facebook-centered robustness for mobile75 G2012"
di as text "Started: $S_DATE $S_TIME"

*******************************************************
* 1. Build mobile75 timing and Facebook-at-mobile75 class
*******************************************************

use "`sc_sidecar_dta'", clear

keep iso3 canonical_country year mobile_cell_subs_per100 sc_facebook ///
    sc_top_platform sc_top_share sc_hhi sc_core_present
drop if missing(iso3) | missing(year)
bysort iso3 year: keep if _n == 1
sort iso3 year

tempfile sc_country_year
save "`sc_country_year'", replace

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

gen str32 timing_status = "treated_clean_period"
replace timing_status = "never_or_no_clean_post" if g_persist_period == 0
replace timing_status = "no_clean_preperiod" if missing(g_persist_period)

gen str24 clean_cohort_era = ""
replace clean_cohort_era = "pre_2006" if g_persist_period > 0 & g_persist_period < 2006
replace clean_cohort_era = "transition_2006_2009" if inrange(g_persist_period, 2006, 2008)
replace clean_cohort_era = "early_2010_2013" if inrange(g_persist_period, 2010, 2012)
replace clean_cohort_era = "late_2014_2018" if inrange(g_persist_period, 2014, 2018)
replace clean_cohort_era = "never_or_no_clean_post" if g_persist_period == 0
replace clean_cohort_era = "no_clean_preperiod" if missing(g_persist_period)

tempfile timing_without_fb
save "`timing_without_fb'", replace

use "`sc_country_year'", clear
merge m:1 iso3 using "`timing_without_fb'", keep(match) nogen
keep if !missing(first_persist_year)
keep if year >= first_persist_year
keep if !missing(sc_facebook)
sort iso3 year
bysort iso3: keep if _n == 1

keep iso3 year sc_facebook sc_top_platform sc_top_share sc_hhi
rename year fb_obs_year_m75
rename sc_facebook fb_at_m75
rename sc_top_platform fb_top_platform_m75
rename sc_top_share fb_top_share_m75
rename sc_hhi fb_hhi_m75

tempfile fb_at_mobile75
save "`fb_at_mobile75'", replace

use "`timing_without_fb'", clear
merge 1:1 iso3 using "`fb_at_mobile75'", nogen

gen byte fb_centered_m75 = fb_at_m75 >= `fb_centered_threshold' if !missing(fb_at_m75)
gen byte fb_relevant_m75 = fb_at_m75 >= 50 if !missing(fb_at_m75)

gen str36 fb_class_m75 = "not_observed"
replace fb_class_m75 = "facebook_centered" if fb_centered_m75 == 1
replace fb_class_m75 = "facebook_relevant_not_centered" if ///
    fb_relevant_m75 == 1 & fb_centered_m75 == 0
replace fb_class_m75 = "not_facebook_centered" if ///
    fb_relevant_m75 == 0 & fb_centered_m75 == 0

tempfile treatment_timing
save "`treatment_timing'", replace

*******************************************************
* 2. Prepare biennial female-depression age 25-39 panel
*******************************************************

use "`panel_dta'", clear

keep if cause_std == "depression"
keep if measure_std == "prevalence"
keep if metric_std == "percent"
keep if sex_std == "female"
keep if inlist(age_std, "25_29", "30_34", "35_39")
keep if inrange(year, `min_year', `max_year')
drop if missing(iso3) | missing(year)

merge m:1 iso3 using "`treatment_timing'", keep(match) nogen

gen double outcome_pp = val * 100
label var outcome_pp "GBD depression prevalence, percentage points"

gen int period_start = 2000 + 2 * floor((year - 2000) / 2)
gen int period_end = period_start + 1
keep if period_start >= 2000 & period_end <= 2019

gen byte mixed_transition_period = ///
    !missing(drop_transition_period) & period_start == drop_transition_period

gen byte context_risk_drop = inlist(iso3, "IRN", "SDN", "ZWE")
gen byte china_drop = iso3 == "CHN"

collapse ///
    (mean) outcome_pp ln_gdp_pc_ppp_2021 mobile_cell_subs_per100 age_start age_end ///
    (count) n_outcome_years=outcome_pp ///
            n_gdp_years=ln_gdp_pc_ppp_2021 ///
            n_mobile_years=mobile_cell_subs_per100 ///
    (max) mixed_transition_period first_treat_second_year ///
          fb_centered_m75 fb_relevant_m75 context_risk_drop china_drop ///
    (firstnm) g_persist_period first_persist_year fb_obs_year_m75 fb_at_m75 ///
              fb_top_share_m75 fb_hhi_m75, ///
    by(iso3 canonical_country clean_cohort_era timing_status fb_class_m75 ///
        fb_top_platform_m75 age_std period_start period_end)

gen byte complete_pair = n_outcome_years == 2 & n_gdp_years == 2

encode iso3, gen(country_id)
label var country_id "Country/entity numeric id from ISO3"

gen byte sample_did = complete_pair == 1 & mixed_transition_period == 0 & ///
    !missing(outcome_pp, ln_gdp_pc_ppp_2021, country_id, period_start, g_persist_period)
label var sample_did "DID_020 threshold-75 biennial female depression sample"

gen byte pre_for_g = sample_did == 1 & period_start == g_persist_period - 2 ///
    & g_persist_period > 0 & g_persist_period < .
gen byte post_at_g = sample_did == 1 & period_start == g_persist_period ///
    & g_persist_period > 0 & g_persist_period < .
bysort age_std iso3: egen has_pre_g = max(pre_for_g)
bysort age_std iso3: egen has_post_g = max(post_at_g)
gen byte first_att_support = has_pre_g == 1 & has_post_g == 1 ///
    & g_persist_period == `target_cohort'

gen str36 g2012_platform_group = ""
replace g2012_platform_group = "not_G2012" if g_persist_period != `target_cohort'
replace g2012_platform_group = "G2012_facebook_centered" if ///
    g_persist_period == `target_cohort' & fb_centered_m75 == 1
replace g2012_platform_group = "G2012_not_facebook_centered" if ///
    g_persist_period == `target_cohort' & fb_centered_m75 != 1

compress

tempfile did_base
save "`did_base'", replace

*******************************************************
* 3. Export G2012 support by platform split
*******************************************************

use "`did_base'", clear
keep if sample_did == 1
keep if g_persist_period == `target_cohort'
egen byte country_age_tag = tag(age_std country_id)
keep if country_age_tag == 1

expand 4
bysort age_std iso3: gen byte variant_id = _n

gen str40 sample_variant = ""
replace sample_variant = "all_G2012" if variant_id == 1
replace sample_variant = "G2012_FB_centered" if variant_id == 2
replace sample_variant = "G2012_not_FB_centered" if variant_id == 3
replace sample_variant = "G2012_FB_centered_no_context" if variant_id == 4

gen str80 variant_description = ""
replace variant_description = "All G2012 mobile75 countries" if variant_id == 1
replace variant_description = "Only G2012 countries with Facebook share >=75 at/after mobile75" if variant_id == 2
replace variant_description = "Only G2012 countries with Facebook share <75 at/after mobile75" if variant_id == 3
replace variant_description = "Only Facebook-centered G2012 countries excluding Iran, Sudan, Zimbabwe" if variant_id == 4

gen byte included_in_variant = 1
replace included_in_variant = 0 if variant_id == 2 & fb_centered_m75 != 1
replace included_in_variant = 0 if variant_id == 3 & fb_centered_m75 == 1
replace included_in_variant = 0 if variant_id == 4 & ///
    (fb_centered_m75 != 1 | context_risk_drop == 1)

keep sample_variant variant_description included_in_variant age_std age_start age_end ///
    iso3 canonical_country first_persist_year g_persist_period ///
    first_treat_second_year has_pre_g has_post_g first_att_support ///
    fb_obs_year_m75 fb_at_m75 fb_centered_m75 fb_relevant_m75 fb_class_m75 ///
    fb_top_platform_m75 fb_top_share_m75 fb_hhi_m75 ///
    context_risk_drop china_drop clean_cohort_era timing_status

sort age_start sample_variant included_in_variant fb_class_m75 canonical_country

export delimited using "$regression_exports/did_020_statcounter_fb_centered_g2012_country_support.csv", replace
export delimited using "$tables/did_020_statcounter_fb_centered_g2012_country_support.csv", replace

*******************************************************
* 4. Estimate platform-split G2012 effects
*******************************************************

tempname results event_post
tempfile results_dta event_dta

postfile `results' ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str40 sample_variant ///
    str80 variant_description ///
    int target_cohort ///
    int n_sample_countries ///
    int n_target_countries ///
    int n_eff_target_countries ///
    int n_eff_fb_centered ///
    int n_eff_not_fb_centered ///
    double beta ///
    double se ///
    double p ///
    double ci95_low ///
    double ci95_high ///
    int csdid_return_code ///
    int group_return_code ///
    int attgt_return_code ///
    using "`results_dta'", replace

postfile `event_post' ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str40 sample_variant ///
    str80 variant_description ///
    int target_cohort ///
    int calendar_period ///
    int event_time ///
    double beta ///
    double se ///
    double ci95_low ///
    double ci95_high ///
    double p ///
    using "`event_dta'", replace

foreach age of local age_levels {

    foreach variant of local sample_variants {

        use "`did_base'", clear
        keep if age_std == "`age'"

        local sample_if "sample_did == 1"
        local variant_name "all_G2012"
        local variant_desc "All G2012 mobile75 countries"

        if "`variant'" == "g2012_fb_centered" {
            local sample_if "sample_did == 1 & !(g_persist_period == `target_cohort' & fb_centered_m75 != 1)"
            local variant_name "G2012_FB_centered"
            local variant_desc "Only G2012 countries with Facebook share >=75 at/after mobile75"
        }
        else if "`variant'" == "g2012_not_fb_centered" {
            local sample_if "sample_did == 1 & !(g_persist_period == `target_cohort' & fb_centered_m75 == 1)"
            local variant_name "G2012_not_FB_centered"
            local variant_desc "Only G2012 countries with Facebook share <75 at/after mobile75"
        }
        else if "`variant'" == "g2012_fb_centered_no_context" {
            local sample_if "sample_did == 1 & !(g_persist_period == `target_cohort' & (fb_centered_m75 != 1 | context_risk_drop == 1))"
            local variant_name "G2012_FB_centered_no_context"
            local variant_desc "Only Facebook-centered G2012 countries excluding Iran, Sudan, Zimbabwe"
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
        egen byte eff_fb_tag = tag(country_id) if `sample_if' ///
            & g_persist_period == `target_cohort' & first_att_support == 1 ///
            & fb_centered_m75 == 1
        egen byte eff_not_fb_tag = tag(country_id) if `sample_if' ///
            & g_persist_period == `target_cohort' & first_att_support == 1 ///
            & fb_centered_m75 != 1

        quietly count if sample_country_tag == 1
        local n_sample = r(N)
        quietly count if target_country_tag == 1
        local n_target = r(N)
        quietly count if eff_country_tag == 1
        local n_eff = r(N)
        quietly count if eff_fb_tag == 1
        local n_eff_fb = r(N)
        quietly count if eff_not_fb_tag == 1
        local n_eff_not_fb = r(N)

        local csdid_rc = .
        local group_rc = .
        local attgt_rc = .
        local beta_group = .
        local se_group = .
        local p_group = .
        local ci95_low_group = .
        local ci95_high_group = .

        if `n_sample' >= 10 & `n_eff' >= 2 {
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

                    forvalues j = 1/`=colsof(M_group)' {
                        local effect_label : word `j' of `group_cols'
                        if lower("`effect_label'") == "g`target_cohort'" {
                            local beta_group = M_group[1, `j']
                            local se_group = M_group[2, `j']
                            local p_group = M_group[4, `j']
                            local ci95_low_group = M_group[5, `j']
                            local ci95_high_group = M_group[6, `j']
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
                                ("`age'") ///
                                (`age_start_val') ///
                                (`age_end_val') ///
                                ("`variant_name'") ///
                                ("`variant_desc'") ///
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
            ("`age'") ///
            (`age_start_val') ///
            (`age_end_val') ///
            ("`variant_name'") ///
            ("`variant_desc'") ///
            (`target_cohort') ///
            (`n_sample') ///
            (`n_target') ///
            (`n_eff') ///
            (`n_eff_fb') ///
            (`n_eff_not_fb') ///
            (`beta_group') ///
            (`se_group') ///
            (`p_group') ///
            (`ci95_low_group') ///
            (`ci95_high_group') ///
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
gen byte sig10 = p < 0.10 if p < .
gen byte sig05 = p < 0.05 if p < .
gen byte sig01 = p < 0.01 if p < .
sort age_start sample_variant

save "$regression_exports/did_020_statcounter_fb_centered_g2012_comparison.dta", replace
export delimited using "$regression_exports/did_020_statcounter_fb_centered_g2012_comparison.csv", replace
export delimited using "$tables/did_020_statcounter_fb_centered_g2012_comparison.csv", replace

use "`event_dta'", clear
sort age_start sample_variant calendar_period

save "$regression_exports/did_020_statcounter_fb_centered_g2012_event_path.dta", replace
export delimited using "$regression_exports/did_020_statcounter_fb_centered_g2012_event_path.csv", replace
export delimited using "$tables/did_020_statcounter_fb_centered_g2012_event_path.csv", replace

di as result "DID_020 StatCounter Facebook-centered G2012 robustness complete. Review outputs in:"
di as result "  $tables/did_020_statcounter_fb_centered_g2012_country_support.csv"
di as result "  $tables/did_020_statcounter_fb_centered_g2012_comparison.csv"
di as result "  $tables/did_020_statcounter_fb_centered_g2012_event_path.csv"

log close

