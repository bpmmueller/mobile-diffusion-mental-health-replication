* Social media, smartphones, and mental health
* DID_008: threshold support audit and targeted female-depression scan
* Created: 2026-06-19
*
* Scope:
* - Candidate persistent mobile thresholds: 50, 75, 100 subscriptions per 100 people.
* - Treatment: first year of two consecutive years at/above threshold,
*   mapped to non-overlapping two-year periods.
* - Outcome: female depression prevalence, ages 20-24, 25-29, 30-34, 35-39.
* - Window: 2000-2019, using complete two-year periods.
* - Purpose: assess effective cohort support before interpreting threshold results.
*
* This script writes audit and targeted estimation outputs for the user to run
* locally in Stata. It does not interpret results.

version 17
clear all
set more off
set linesize 255
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/37_did_threshold_support_targeted_female_depression.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"

capture confirm file "`panel_dta'"
if _rc {
    di as error "Analysis panel Stata file not found: `panel_dta'"
    di as error "Run code/stata/03_import_analysis_panel.do first, or rebuild the analysis panel."
    exit 601
}

local thresholds 50 75 100
local age_levels 20_24 25_29 30_34 35_39

*******************************************************
* 1. Build country-level treatment timing for thresholds
*******************************************************

use "`panel_dta'", clear

keep iso3 canonical_country year mobile_cell_subs_per100
drop if missing(iso3) | missing(year)
bysort iso3 year: keep if _n == 1
sort iso3 year

tempfile country_year_base country_names timing_all
save "`country_year_base'", replace

bysort iso3 (year): keep if _n == 1
keep iso3 canonical_country
save "`country_names'", replace

clear
set obs 0
gen int threshold = .
gen str3 iso3 = ""
gen int first_persist_year = .
gen int treat_pair_start = .
gen byte first_treat_second_year = .
gen int drop_transition_period = .
gen int g_persist_period = .
gen str32 treatment_status = ""
gen str24 clean_cohort_era = ""
save "`timing_all'", replace

foreach threshold of local thresholds {

    use "`country_year_base'", clear
    sort iso3 year

    gen byte above_threshold = mobile_cell_subs_per100 >= `threshold' if !missing(mobile_cell_subs_per100)
    replace above_threshold = 0 if missing(above_threshold)

    bysort iso3 (year): gen byte persist_start = ///
        above_threshold == 1 & above_threshold[_n + 1] == 1 & year[_n + 1] == year + 1
    replace persist_start = 0 if missing(persist_start)

    gen int persist_year_tmp = year if persist_start == 1
    bysort iso3: egen first_persist_year = min(persist_year_tmp)

    bysort iso3 (year): keep if _n == 1
    keep iso3 first_persist_year

    gen int threshold = `threshold'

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

    order threshold iso3 first_persist_year treat_pair_start first_treat_second_year ///
        drop_transition_period g_persist_period treatment_status clean_cohort_era

    append using "`timing_all'"
    sort threshold iso3
    save "`timing_all'", replace
}

use "`timing_all'", clear
merge m:1 iso3 using "`country_names'", keep(match master) nogen
order threshold iso3 canonical_country first_persist_year treat_pair_start ///
    first_treat_second_year drop_transition_period g_persist_period ///
    treatment_status clean_cohort_era
sort threshold g_persist_period iso3
export delimited using "$regression_exports/did_008_threshold_country_timing_biennial.csv", replace
export delimited using "$tables/did_008_threshold_country_timing_biennial.csv", replace

*******************************************************
* 2. Prepare biennial targeted female-depression panel
*******************************************************

use "`panel_dta'", clear

keep if cause_std == "depression"
keep if measure_std == "prevalence"
keep if metric_std == "percent"
keep if sex_std == "female"
keep if inlist(age_std, "20_24", "25_29", "30_34", "35_39")
keep if inrange(year, 2000, 2019)
drop if missing(iso3) | missing(year)

gen double outcome_pp = val * 100
label var outcome_pp "GBD depression prevalence, percentage points"

gen int period_start = 2000 + 2 * floor((year - 2000) / 2)
gen int period_end = period_start + 1
keep if period_start >= 2000 & period_end <= 2019

collapse ///
    (mean) outcome_pp ln_gdp_pc_ppp_2021 mobile_cell_subs_per100 age_start age_end ///
    (count) n_outcome_years=outcome_pp ///
            n_gdp_years=ln_gdp_pc_ppp_2021 ///
            n_mobile_years=mobile_cell_subs_per100, ///
    by(iso3 canonical_country age_std period_start period_end)

joinby iso3 using "`timing_all'"

gen byte mixed_transition_period = ///
    !missing(drop_transition_period) & period_start == drop_transition_period

gen byte complete_pair = n_outcome_years == 2 & n_gdp_years == 2

encode iso3, gen(country_id)
label var country_id "Country/entity numeric id from ISO3"

gen byte sample_did = complete_pair == 1 & mixed_transition_period == 0 & ///
    !missing(outcome_pp, ln_gdp_pc_ppp_2021, country_id, period_start, g_persist_period)
label var sample_did "DID_008 biennial targeted female depression sample"

gen str12 cohort_bin = ""
replace cohort_bin = "never" if g_persist_period == 0
replace cohort_bin = "2002_2004" if inrange(g_persist_period, 2002, 2004)
replace cohort_bin = "2006_2008" if inrange(g_persist_period, 2006, 2008)
replace cohort_bin = "2010_2012" if inrange(g_persist_period, 2010, 2012)
replace cohort_bin = "2014_2018" if inrange(g_persist_period, 2014, 2018)
replace cohort_bin = "no_clean_pre" if missing(g_persist_period)

compress

tempfile did_base
save "`did_base'", replace

*******************************************************
* 3. Effective support audit
*******************************************************

use "`did_base'", clear
keep if sample_did == 1
keep if g_persist_period > 0 & g_persist_period < .

gen byte pre_for_g = period_start == g_persist_period - 2
gen byte post_at_g = period_start == g_persist_period

bysort threshold age_std iso3: egen has_pre_g = max(pre_for_g)
bysort threshold age_std iso3: egen has_post_g = max(post_at_g)

egen byte support_country_tag = tag(threshold age_std iso3)
keep if support_country_tag == 1

gen byte first_att_support = has_pre_g == 1 & has_post_g == 1

keep threshold age_std age_start age_end iso3 canonical_country ///
    first_persist_year g_persist_period first_treat_second_year ///
    clean_cohort_era has_pre_g has_post_g first_att_support

sort threshold age_start g_persist_period canonical_country

tempfile eff_country_support
save "`eff_country_support'", replace

export delimited using "$regression_exports/did_008_threshold_effective_country_support.csv", replace
export delimited using "$tables/did_008_threshold_effective_country_support.csv", replace

use "`eff_country_support'", clear
gen byte one_country = 1
gen byte first_year_cross = first_treat_second_year == 0
gen byte second_year_cross = first_treat_second_year == 1

collapse ///
    (sum) n_sample_countries = one_country ///
          n_first_year_cross = first_year_cross ///
          n_second_year_cross = second_year_cross ///
          n_eff_first_att = first_att_support, ///
    by(threshold age_std age_start age_end g_persist_period clean_cohort_era)

sort threshold age_start g_persist_period
export delimited using "$regression_exports/did_008_threshold_cohort_support.csv", replace
export delimited using "$tables/did_008_threshold_cohort_support.csv", replace

*******************************************************
* 4. Targeted threshold estimates
*******************************************************

tempname samples compact group
tempfile samples_dta compact_dta group_dta

postfile `samples' ///
    str110 spec_id ///
    int threshold ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str12 sex ///
    int candidate_obs ///
    int candidate_countries ///
    int incomplete_outcome_pair_obs ///
    int incomplete_gdp_pair_obs ///
    int mixed_transition_pair_obs ///
    int missing_treatment_obs ///
    int analysis_obs ///
    int analysis_countries ///
    int n_treated_countries ///
    int n_controls ///
    int n_no_clean_pre_countries ///
    int n_eff_first_att ///
    int csdid_return_code ///
    using "`samples_dta'", replace

postfile `compact' ///
    str110 spec_id ///
    int threshold ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str12 sex ///
    int analysis_obs ///
    int analysis_countries ///
    int n_treated_countries ///
    int n_controls ///
    int n_eff_first_att ///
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

postfile `group' ///
    str110 spec_id ///
    int threshold ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str12 sex ///
    str24 effect_label ///
    int cohort_period ///
    int n_cohort_countries ///
    int n_eff_first_att ///
    double beta ///
    double se ///
    double p_value ///
    double ci95_low ///
    double ci95_high ///
    using "`group_dta'", replace

foreach threshold of local thresholds {
    foreach age of local age_levels {

        local spec_id "DID_008_m`threshold'_female_depression_`age'_biennial"

        di as text "------------------------------------------------------------"
        di as text "Running `spec_id'"

        preserve
            use "`did_base'", clear
            keep if threshold == `threshold'
            keep if age_std == "`age'"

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

            isid country_id period_start

            egen byte candidate_country_tag = tag(country_id)
            quietly count if candidate_country_tag == 1
            local candidate_countries = r(N)

            quietly count if n_outcome_years < 2
            local incomplete_outcome_pair_obs = r(N)

            quietly count if n_gdp_years < 2
            local incomplete_gdp_pair_obs = r(N)

            quietly count if mixed_transition_period == 1
            local mixed_transition_pair_obs = r(N)

            quietly count if missing(g_persist_period)
            local missing_treatment_obs = r(N)

            egen byte sample_country_tag = tag(country_id) if sample_did == 1
            quietly count if sample_did == 1
            local analysis_obs = r(N)

            quietly count if sample_country_tag == 1
            local analysis_countries = r(N)

            quietly count if sample_country_tag == 1 & g_persist_period > 0 & g_persist_period < .
            local n_treated_countries = r(N)

            quietly count if sample_country_tag == 1 & g_persist_period == 0
            local n_controls = r(N)

            quietly count if candidate_country_tag == 1 & missing(g_persist_period)
            local n_no_clean_pre_countries = r(N)

            gen byte pre_for_g = sample_did == 1 & period_start == g_persist_period - 2 ///
                & g_persist_period > 0 & g_persist_period < .
            gen byte post_at_g = sample_did == 1 & period_start == g_persist_period ///
                & g_persist_period > 0 & g_persist_period < .
            bysort country_id: egen has_pre_g = max(pre_for_g)
            bysort country_id: egen has_post_g = max(post_at_g)
            egen byte treated_country_tag = tag(country_id) if sample_did == 1 ///
                & g_persist_period > 0 & g_persist_period < .

            quietly count if treated_country_tag == 1 & has_pre_g == 1 & has_post_g == 1
            local n_eff_first_att = r(N)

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
                ivar(country_id) time(period_start) gvar(g_persist_period) ///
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

                capture noisily estat event, window(-6 6)
                local event_rc = _rc
                if `event_rc' == 0 {
                    matrix M_event = r(table)
                    local event_cols : colnames M_event
                    forvalues j = 1/`=colsof(M_event)' {
                        local effect_label : word `j' of `event_cols'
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
                    }
                }

                capture noisily estat pretrend, window(-6 -2)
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
                        local effect_lower = lower("`effect_label'")
                        local cohort_period = .
                        local n_g = .
                        local n_eff_g = .

                        if "`effect_lower'" == "gaverage" {
                            local group_avg_beta = M_group[1, `j']
                            local group_avg_se = M_group[2, `j']
                            local group_avg_p = M_group[4, `j']

                            local n_g = `n_treated_countries'
                            local n_eff_g = `n_eff_first_att'
                        }
                        else if substr("`effect_lower'", 1, 1) == "g" {
                            local cohort_period = real(substr("`effect_label'", 2, .))
                            quietly count if sample_country_tag == 1 & g_persist_period == `cohort_period'
                            local n_g = r(N)
                            quietly count if treated_country_tag == 1 & ///
                                g_persist_period == `cohort_period' & has_pre_g == 1 & has_post_g == 1
                            local n_eff_g = r(N)
                        }

                        post `group' ///
                            ("`spec_id'") ///
                            (`threshold') ///
                            ("`age'") ///
                            (`age_start_val') ///
                            (`age_end_val') ///
                            ("female") ///
                            ("`effect_label'") ///
                            (`cohort_period') ///
                            (`n_g') ///
                            (`n_eff_g') ///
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
                (`threshold') ///
                ("`age'") ///
                (`age_start_val') ///
                (`age_end_val') ///
                ("female") ///
                (`candidate_obs') ///
                (`candidate_countries') ///
                (`incomplete_outcome_pair_obs') ///
                (`incomplete_gdp_pair_obs') ///
                (`mixed_transition_pair_obs') ///
                (`missing_treatment_obs') ///
                (`analysis_obs') ///
                (`analysis_countries') ///
                (`n_treated_countries') ///
                (`n_controls') ///
                (`n_no_clean_pre_countries') ///
                (`n_eff_first_att') ///
                (`csdid_rc')

            post `compact' ///
                ("`spec_id'") ///
                (`threshold') ///
                ("`age'") ///
                (`age_start_val') ///
                (`age_end_val') ///
                ("female") ///
                (`analysis_obs') ///
                (`analysis_countries') ///
                (`n_treated_countries') ///
                (`n_controls') ///
                (`n_eff_first_att') ///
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

postclose `samples'
postclose `compact'
postclose `group'

use "`samples_dta'", clear
sort threshold age_start
export delimited using "$regression_exports/did_008_threshold_targeted_samples.csv", replace
export delimited using "$tables/did_008_threshold_targeted_samples.csv", replace

use "`compact_dta'", clear
sort threshold age_start
export delimited using "$regression_exports/did_008_threshold_targeted_compact.csv", replace
export delimited using "$tables/did_008_threshold_targeted_compact.csv", replace

use "`group_dta'", clear
sort threshold age_start cohort_period effect_label
export delimited using "$regression_exports/did_008_threshold_targeted_group.csv", replace
export delimited using "$tables/did_008_threshold_targeted_group.csv", replace

di as result "DID_008 threshold support and targeted female-depression scan complete. Review outputs in:"
di as result "  $tables/did_008_threshold_country_timing_biennial.csv"
di as result "  $tables/did_008_threshold_effective_country_support.csv"
di as result "  $tables/did_008_threshold_cohort_support.csv"
di as result "  $tables/did_008_threshold_targeted_samples.csv"
di as result "  $tables/did_008_threshold_targeted_compact.csv"
di as result "  $tables/did_008_threshold_targeted_group.csv"

log close

