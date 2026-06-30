* Social media, smartphones, and mental health
* DID_006: targeted cohort-era heterogeneity after biennial smoothing
* Created: 2026-06-19
*
* Scope:
* - Estimator: Callaway and Sant'Anna csdid.
* - Treatment: first year of two consecutive years with mobile subscriptions >= 100,
*   mapped to first clean treated two-year period.
* - Window: 2000-2019, using complete two-year periods.
* - Outcomes: depression and anxiety prevalence.
* - Cells: all ages plus ages 20-24, 25-29, 30-34, and 35-39;
*   both sexes, female, and male.
* - Control: two-year average log GDP per capita PPP, constant 2021 international dollars.
*
* This script writes targeted cohort-era heterogeneity outputs for the user to run
* locally in Stata. It does not interpret results.

version 17
clear all
set more off
set linesize 255
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/35_did_cohort_era_heterogeneity.log", replace text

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
* 2. Prepare biennial targeted outcome-age-sex panel
*******************************************************

use "`panel_dta'", clear

keep if inlist(cause_std, "depression", "anxiety")
keep if measure_std == "prevalence"
keep if metric_std == "percent"
keep if inrange(year, 2000, 2019)
keep if inlist(age_std, "all_ages", "20_24", "25_29", "30_34", "35_39")
keep if inlist(sex_std, "both", "female", "male")
drop if missing(iso3) | missing(year)

merge m:1 iso3 using "`treatment_timing'", keep(match) nogen

gen double outcome_pp = val * 100
label var outcome_pp "GBD outcome, percentage points"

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
    (firstnm) g_m100_persist_period first_m100_persist, ///
    by(iso3 canonical_country clean_cohort_era cause_std measure_std metric_std age_std sex_std period_start period_end)

gen byte complete_pair = n_outcome_years == 2 & n_gdp_years == 2

encode iso3, gen(country_id)
label var country_id "Country/entity numeric id from ISO3"

gen byte sample_did = complete_pair == 1 & mixed_transition_period == 0 & ///
    !missing(outcome_pp, ln_gdp_pc_ppp_2021, country_id, period_start, g_m100_persist_period)
label var sample_did "DID_006 biennial targeted analysis sample"

compress

tempfile did_base
save "`did_base'", replace

*******************************************************
* 3. Initialize result files
*******************************************************

tempname cell_summary era_results contrast_results group_results samples
tempfile cell_summary_dta era_results_dta contrast_results_dta group_results_dta samples_dta

postfile `samples' ///
    str110 spec_id ///
    str30 outcome ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str12 sex ///
    str28 cell_role ///
    int candidate_obs ///
    int candidate_countries ///
    int incomplete_outcome_pair_obs ///
    int incomplete_gdp_pair_obs ///
    int mixed_transition_pair_obs ///
    int missing_treatment_obs ///
    int analysis_obs ///
    int analysis_countries ///
    int n_treated_countries ///
    int n_never_or_no_clean_post ///
    int n_no_clean_pre_countries ///
    int n_pre_2006 ///
    int n_transition_2006_2009 ///
    int n_early_2010_2013 ///
    int n_late_2014_2018 ///
    int csdid_return_code ///
    using "`samples_dta'", replace

postfile `cell_summary' ///
    str110 spec_id ///
    str30 outcome ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str12 sex ///
    str28 cell_role ///
    int analysis_obs ///
    int analysis_countries ///
    int n_treated_countries ///
    int n_never_or_no_clean_post ///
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
    int csdid_return_code ///
    int simple_return_code ///
    int event_return_code ///
    int pretrend_return_code ///
    int group_return_code ///
    using "`cell_summary_dta'", replace

postfile `era_results' ///
    str110 spec_id ///
    str30 outcome ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str12 sex ///
    str28 cell_role ///
    str16 era_id ///
    str32 era_label ///
    str80 cohort_periods ///
    int n_cohorts ///
    int n_treated_countries_era ///
    double beta ///
    double se ///
    double p_value ///
    double ci95_low ///
    double ci95_high ///
    using "`era_results_dta'", replace

postfile `contrast_results' ///
    str110 spec_id ///
    str30 outcome ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str12 sex ///
    str28 cell_role ///
    str40 contrast_id ///
    str32 era_a ///
    str32 era_b ///
    int n_treated_countries_a ///
    int n_treated_countries_b ///
    double beta_diff ///
    double se_diff ///
    double p_value ///
    double ci95_low ///
    double ci95_high ///
    using "`contrast_results_dta'", replace

postfile `group_results' ///
    str110 spec_id ///
    str30 outcome ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str12 sex ///
    str28 cell_role ///
    str40 effect_label ///
    int cohort_period ///
    str32 cohort_era ///
    int n_treated_countries_cohort ///
    double beta ///
    double se ///
    double p_value ///
    double ci95_low ///
    double ci95_high ///
    using "`group_results_dta'", replace

*******************************************************
* 4. Run targeted csdid models and cohort-era aggregations
*******************************************************

local outcomes depression anxiety
local age_levels all_ages 20_24 25_29 30_34 35_39
local sex_levels both female male

local era_ids pre06 trans0609 early1013 late1418 pre10 post10
local era_label_pre06 "pre_2006"
local era_label_trans0609 "transition_2006_2009"
local era_label_early1013 "early_smartphone_2010_2013"
local era_label_late1418 "late_smartphone_2014_2018"
local era_label_pre10 "pre_2010"
local era_label_post10 "post_2010"

local contrast_ids c1 c2 c3 c4 c5

foreach outcome of local outcomes {
    foreach age of local age_levels {
        foreach sex of local sex_levels {

            local spec_id "DID_006_`outcome'_`age'_`sex'_m100p_biennial_cohort_era"

            local cell_role "target_20_39"
            if "`age'" == "all_ages" local cell_role "benchmark_all_ages"
            if "`sex'" == "both" & "`age'" != "all_ages" local cell_role "target_both_sexes"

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

                quietly count if missing(g_m100_persist_period)
                local missing_treatment_obs = r(N)

                egen byte sample_country_tag = tag(country_id) if sample_did == 1
                quietly count if sample_did == 1
                local analysis_obs = r(N)

                quietly count if sample_country_tag == 1
                local analysis_countries = r(N)

                quietly count if sample_country_tag == 1 & g_m100_persist_period > 0
                local n_treated_countries = r(N)

                quietly count if sample_country_tag == 1 & g_m100_persist_period == 0
                local n_never_or_no_clean_post = r(N)

                quietly count if candidate_country_tag == 1 & missing(g_m100_persist_period)
                local n_no_clean_pre_countries = r(N)

                quietly count if sample_country_tag == 1 & g_m100_persist_period > 0 & g_m100_persist_period < 2006
                local n_pre_2006 = r(N)

                quietly count if sample_country_tag == 1 & inrange(g_m100_persist_period, 2006, 2008)
                local n_transition_2006_2009 = r(N)

                quietly count if sample_country_tag == 1 & inrange(g_m100_persist_period, 2010, 2012)
                local n_early_2010_2013 = r(N)

                quietly count if sample_country_tag == 1 & inrange(g_m100_persist_period, 2014, 2018)
                local n_late_2014_2018 = r(N)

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

                capture noisily csdid outcome_pp ln_gdp_pc_ppp_2021 if sample_did == 1, ///
                    ivar(country_id) time(period_start) gvar(g_m100_persist_period) ///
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
                        matrix B_group = r(b)
                        matrix V_group = r(V)
                        local group_cols : colnames B_group
                        local K = colsof(B_group)

                        foreach era of local era_ids {
                            tempname W
                            matrix `W' = J(1, `K', 0)
                            local n_era = 0
                            local n_cohorts = 0
                            local cohort_periods ""

                            forvalues j = 1/`K' {
                                local effect_label : word `j' of `group_cols'
                                local effect_lower = lower("`effect_label'")
                                local cohort_period = .

                                if substr("`effect_lower'", 1, 1) == "g" & "`effect_lower'" != "gaverage" {
                                    local cohort_period = real(substr("`effect_label'", 2, .))
                                }

                                local in_era = 0
                                if `cohort_period' < . {
                                    if "`era'" == "pre06" & `cohort_period' < 2006 {
                                        local in_era = 1
                                    }
                                    if "`era'" == "trans0609" & inrange(`cohort_period', 2006, 2008) {
                                        local in_era = 1
                                    }
                                    if "`era'" == "early1013" & inrange(`cohort_period', 2010, 2012) {
                                        local in_era = 1
                                    }
                                    if "`era'" == "late1418" & inrange(`cohort_period', 2014, 2018) {
                                        local in_era = 1
                                    }
                                    if "`era'" == "pre10" & `cohort_period' < 2010 {
                                        local in_era = 1
                                    }
                                    if "`era'" == "post10" & inrange(`cohort_period', 2010, 2018) {
                                        local in_era = 1
                                    }
                                }

                                if `in_era' == 1 {
                                    quietly count if sample_country_tag == 1 & g_m100_persist_period == `cohort_period'
                                    local n_g = r(N)
                                    if `n_g' > 0 {
                                        local n_era = `n_era' + `n_g'
                                        local n_cohorts = `n_cohorts' + 1
                                        local cohort_periods "`cohort_periods' `cohort_period'"
                                    }
                                }
                            }

                            if `n_era' > 0 {
                                forvalues j = 1/`K' {
                                    local effect_label : word `j' of `group_cols'
                                    local effect_lower = lower("`effect_label'")
                                    local cohort_period = .

                                    if substr("`effect_lower'", 1, 1) == "g" & "`effect_lower'" != "gaverage" {
                                        local cohort_period = real(substr("`effect_label'", 2, .))
                                    }

                                    local in_era = 0
                                    if `cohort_period' < . {
                                        if "`era'" == "pre06" & `cohort_period' < 2006 {
                                            local in_era = 1
                                        }
                                        if "`era'" == "trans0609" & inrange(`cohort_period', 2006, 2008) {
                                            local in_era = 1
                                        }
                                        if "`era'" == "early1013" & inrange(`cohort_period', 2010, 2012) {
                                            local in_era = 1
                                        }
                                        if "`era'" == "late1418" & inrange(`cohort_period', 2014, 2018) {
                                            local in_era = 1
                                        }
                                        if "`era'" == "pre10" & `cohort_period' < 2010 {
                                            local in_era = 1
                                        }
                                        if "`era'" == "post10" & inrange(`cohort_period', 2010, 2018) {
                                            local in_era = 1
                                        }
                                    }

                                    if `in_era' == 1 {
                                        quietly count if sample_country_tag == 1 & g_m100_persist_period == `cohort_period'
                                        local n_g = r(N)
                                        if `n_g' > 0 {
                                            matrix `W'[1, `j'] = `n_g' / `n_era'
                                        }
                                    }
                                }

                                matrix W_`era' = `W'
                                local n_`era' = `n_era'
                                local periods_`era' "`cohort_periods'"

                                tempname Bera Vera
                                matrix `Bera' = W_`era' * B_group'
                                matrix `Vera' = W_`era' * V_group * W_`era''

                                local beta_val = `Bera'[1, 1]
                                local var_val = `Vera'[1, 1]
                                local se_val = .
                                if `var_val' < . & `var_val' >= -1e-10 {
                                    local se_val = sqrt(max(`var_val', 0))
                                }

                                local p_val = .
                                local ci_low = .
                                local ci_high = .
                                if `beta_val' < . & `se_val' < . & `se_val' > 0 {
                                    local p_val = 2 * normal(-abs(`beta_val' / `se_val'))
                                    local ci_low = `beta_val' - invnormal(0.975) * `se_val'
                                    local ci_high = `beta_val' + invnormal(0.975) * `se_val'
                                }

                                local era_label "`era_label_`era''"

                                post `era_results' ///
                                    ("`spec_id'") ///
                                    ("`outcome'") ///
                                    ("`age'") ///
                                    (`age_start_val') ///
                                    (`age_end_val') ///
                                    ("`sex'") ///
                                    ("`cell_role'") ///
                                    ("`era'") ///
                                    ("`era_label'") ///
                                    ("`cohort_periods'") ///
                                    (`n_cohorts') ///
                                    (`n_era') ///
                                    (`beta_val') ///
                                    (`se_val') ///
                                    (`p_val') ///
                                    (`ci_low') ///
                                    (`ci_high')
                            }
                            else {
                                matrix W_`era' = `W'
                                local n_`era' = 0
                                local periods_`era' ""
                            }
                        }

                        forvalues j = 1/`K' {
                            local effect_label : word `j' of `group_cols'
                            local effect_lower = lower("`effect_label'")
                            local cohort_period = .
                            local cohort_era ""
                            local n_cohort = .

                            if substr("`effect_lower'", 1, 1) == "g" & "`effect_lower'" != "gaverage" {
                                local cohort_period = real(substr("`effect_label'", 2, .))

                                if `cohort_period' < 2006 {
                                    local cohort_era "pre_2006"
                                }
                                else if inrange(`cohort_period', 2006, 2008) {
                                    local cohort_era "transition_2006_2009"
                                }
                                else if inrange(`cohort_period', 2010, 2012) {
                                    local cohort_era "early_2010_2013"
                                }
                                else if inrange(`cohort_period', 2014, 2018) {
                                    local cohort_era "late_2014_2018"
                                }

                                quietly count if sample_country_tag == 1 & g_m100_persist_period == `cohort_period'
                                local n_cohort = r(N)
                            }

                            post `group_results' ///
                                ("`spec_id'") ///
                                ("`outcome'") ///
                                ("`age'") ///
                                (`age_start_val') ///
                                (`age_end_val') ///
                                ("`sex'") ///
                                ("`cell_role'") ///
                                ("`effect_label'") ///
                                (`cohort_period') ///
                                ("`cohort_era'") ///
                                (`n_cohort') ///
                                (M_group[1, `j']) ///
                                (M_group[2, `j']) ///
                                (M_group[4, `j']) ///
                                (M_group[5, `j']) ///
                                (M_group[6, `j'])
                        }

                        foreach contrast of local contrast_ids {
                            local contrast_label ""
                            local era_a ""
                            local era_b ""

                            if "`contrast'" == "c1" {
                                local contrast_label "post2010_minus_pre2010"
                                local era_a "post10"
                                local era_b "pre10"
                            }
                            if "`contrast'" == "c2" {
                                local contrast_label "early2010_2013_minus_transition"
                                local era_a "early1013"
                                local era_b "trans0609"
                            }
                            if "`contrast'" == "c3" {
                                local contrast_label "late2014_2018_minus_transition"
                                local era_a "late1418"
                                local era_b "trans0609"
                            }
                            if "`contrast'" == "c4" {
                                local contrast_label "late2014_2018_minus_pre2006"
                                local era_a "late1418"
                                local era_b "pre06"
                            }
                            if "`contrast'" == "c5" {
                                local contrast_label "late2014_2018_minus_early2010_2013"
                                local era_a "late1418"
                                local era_b "early1013"
                            }

                            local n_a = `n_`era_a''
                            local n_b = `n_`era_b''

                            if `n_a' > 0 & `n_b' > 0 {
                                tempname Wdiff Bdiff Vdiff
                                matrix `Wdiff' = W_`era_a' - W_`era_b'
                                matrix `Bdiff' = `Wdiff' * B_group'
                                matrix `Vdiff' = `Wdiff' * V_group * `Wdiff''

                                local beta_diff = `Bdiff'[1, 1]
                                local var_diff = `Vdiff'[1, 1]
                                local se_diff = .
                                if `var_diff' < . & `var_diff' >= -1e-10 {
                                    local se_diff = sqrt(max(`var_diff', 0))
                                }

                                local p_diff = .
                                local ci_diff_low = .
                                local ci_diff_high = .
                                if `beta_diff' < . & `se_diff' < . & `se_diff' > 0 {
                                    local p_diff = 2 * normal(-abs(`beta_diff' / `se_diff'))
                                    local ci_diff_low = `beta_diff' - invnormal(0.975) * `se_diff'
                                    local ci_diff_high = `beta_diff' + invnormal(0.975) * `se_diff'
                                }

                                local era_a_label "`era_label_`era_a''"
                                local era_b_label "`era_label_`era_b''"

                                post `contrast_results' ///
                                    ("`spec_id'") ///
                                    ("`outcome'") ///
                                    ("`age'") ///
                                    (`age_start_val') ///
                                    (`age_end_val') ///
                                    ("`sex'") ///
                                    ("`cell_role'") ///
                                    ("`contrast_label'") ///
                                    ("`era_a_label'") ///
                                    ("`era_b_label'") ///
                                    (`n_a') ///
                                    (`n_b') ///
                                    (`beta_diff') ///
                                    (`se_diff') ///
                                    (`p_diff') ///
                                    (`ci_diff_low') ///
                                    (`ci_diff_high')
                            }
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
                    ("`cell_role'") ///
                    (`candidate_obs') ///
                    (`candidate_countries') ///
                    (`incomplete_outcome_pair_obs') ///
                    (`incomplete_gdp_pair_obs') ///
                    (`mixed_transition_pair_obs') ///
                    (`missing_treatment_obs') ///
                    (`analysis_obs') ///
                    (`analysis_countries') ///
                    (`n_treated_countries') ///
                    (`n_never_or_no_clean_post') ///
                    (`n_no_clean_pre_countries') ///
                    (`n_pre_2006') ///
                    (`n_transition_2006_2009') ///
                    (`n_early_2010_2013') ///
                    (`n_late_2014_2018') ///
                    (`csdid_rc')

                post `cell_summary' ///
                    ("`spec_id'") ///
                    ("`outcome'") ///
                    ("`age'") ///
                    (`age_start_val') ///
                    (`age_end_val') ///
                    ("`sex'") ///
                    ("`cell_role'") ///
                    (`analysis_obs') ///
                    (`analysis_countries') ///
                    (`n_treated_countries') ///
                    (`n_never_or_no_clean_post') ///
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
postclose `cell_summary'
postclose `era_results'
postclose `contrast_results'
postclose `group_results'

*******************************************************
* 5. Export result datasets
*******************************************************

use "`samples_dta'", clear
sort outcome age_start age_group sex
export delimited using "$regression_exports/did_006_cohort_era_heterogeneity_samples.csv", replace
export delimited using "$tables/did_006_cohort_era_heterogeneity_samples.csv", replace

use "`cell_summary_dta'", clear
sort outcome age_start age_group sex
export delimited using "$regression_exports/did_006_cohort_era_heterogeneity_cell_summary.csv", replace
export delimited using "$tables/did_006_cohort_era_heterogeneity_cell_summary.csv", replace

use "`era_results_dta'", clear
sort outcome age_start age_group sex era_id
export delimited using "$regression_exports/did_006_cohort_era_heterogeneity_era.csv", replace
export delimited using "$tables/did_006_cohort_era_heterogeneity_era.csv", replace

use "`contrast_results_dta'", clear
sort outcome age_start age_group sex contrast_id
export delimited using "$regression_exports/did_006_cohort_era_heterogeneity_contrasts.csv", replace
export delimited using "$tables/did_006_cohort_era_heterogeneity_contrasts.csv", replace

use "`group_results_dta'", clear
sort outcome age_start age_group sex cohort_period effect_label
export delimited using "$regression_exports/did_006_cohort_era_heterogeneity_group.csv", replace
export delimited using "$tables/did_006_cohort_era_heterogeneity_group.csv", replace

di as result "DID_006 cohort-era heterogeneity test complete. Review outputs in:"
di as result "  $tables/did_006_cohort_era_heterogeneity_cell_summary.csv"
di as result "  $tables/did_006_cohort_era_heterogeneity_era.csv"
di as result "  $tables/did_006_cohort_era_heterogeneity_contrasts.csv"
di as result "  $tables/did_006_cohort_era_heterogeneity_group.csv"
di as result "  $tables/did_006_cohort_era_heterogeneity_samples.csv"

log close

