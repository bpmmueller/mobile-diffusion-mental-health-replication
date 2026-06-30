* Social media, smartphones, and mental health
* DID_016: G2012 full-pre-period and joint-drop cohort event studies
* Created: 2026-06-19
*
* Scope:
* - Follow-up to DID_015.
* - Threshold: first year of two consecutive years with mobile subscriptions >= 75.
* - Cohort-specific ATT(g,t) path for G2012.
* - Outcome: female depression prevalence, ages 25-29, 30-34, and 35-39.
* - Window: biennial 2000-2019 panel.
* - Sample variants: full sample; drop Iran, Sudan, and Zimbabwe.
*
* This script writes robustness tables and graphs for the user to run locally in Stata.
* It does not interpret results.

version 17
clear all
set more off
set linesize 255
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/45_did_threshold75_g2012_fullpre_jointdrop_female_depression.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"
local threshold 75
local target_cohort 2012
local min_year 2000
local max_year 2019
local age_levels 25_29 30_34 35_39
local graph_window_min -10
local graph_window_max 6

capture confirm file "`panel_dta'"
if _rc {
    di as error "Analysis panel Stata file not found: `panel_dta'"
    di as error "Run code/stata/03_import_analysis_panel.do first, or rebuild the analysis panel."
    exit 601
}

di as text "DID_016: G2012 full-pre-period and joint-drop cohort event studies"
di as text "Started: $S_DATE $S_TIME"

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
* 2. Prepare selected biennial outcome panel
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
label var sample_did "DID_016 threshold-75 G2012 full-pre/joint-drop sample"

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

compress

tempfile did_base
save "`did_base'", replace

*******************************************************
* 3. Export G2012 country support by sample variant
*******************************************************

tempfile support_full support_drop

use "`did_base'", clear
keep if sample_did == 1
keep if g_persist_period == `target_cohort'
egen byte country_age_tag = tag(age_std country_id)
keep if country_age_tag == 1
gen str24 sample_variant = "full_sample"
save "`support_full'", replace

keep if context_risk_drop == 0
replace sample_variant = "drop_IRN_SDN_ZWE"
save "`support_drop'", replace

use "`support_full'", clear
append using "`support_drop'"

keep sample_variant age_std age_start age_end iso3 canonical_country ///
    first_persist_year g_persist_period first_treat_second_year has_pre_g ///
    has_post_g first_att_support context_risk_drop
sort sample_variant age_start context_risk_drop first_att_support canonical_country

export delimited using "$regression_exports/did_016_g2012_fullpre_jointdrop_country_support.csv", replace
export delimited using "$tables/did_016_g2012_fullpre_jointdrop_country_support.csv", replace

*******************************************************
* 4. Estimate and export G2012-specific ATT(g,t) paths
*******************************************************

tempname event_post summary_post
tempfile event_dta summary_dta

postfile `event_post' ///
    str110 spec_id ///
    str24 sample_variant ///
    str80 graph_id ///
    str80 graph_title ///
    str80 cell_title ///
    str30 outcome ///
    str12 sex ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    int threshold ///
    int target_cohort ///
    int calendar_period ///
    int event_time ///
    double beta ///
    double se ///
    double ci95_low ///
    double ci95_high ///
    double p ///
    using "`event_dta'", replace

postfile `summary_post' ///
    str110 spec_id ///
    str24 sample_variant ///
    str80 graph_id ///
    str80 graph_title ///
    str80 cell_title ///
    str30 outcome ///
    str12 sex ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    int threshold ///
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
    using "`summary_dta'", replace

foreach variant in full_sample drop_irn_sdn_zwe {
    local variant_label "full_sample"
    local variant_title "Full sample"
    local variant_file "full_sample"

    if "`variant'" == "drop_irn_sdn_zwe" {
        local variant_label "drop_IRN_SDN_ZWE"
        local variant_title "Drop Iran, Sudan, Zimbabwe"
        local variant_file "drop_irn_sdn_zwe"
    }

    foreach age of local age_levels {
        use "`did_base'", clear
        keep if age_std == "`age'"
        keep if sample_did == 1

        if "`variant'" == "drop_irn_sdn_zwe" {
            keep if context_risk_drop == 0
        }

        local age_label = subinstr("`age'", "_", "-", .)
        local graph_id "`variant_file'_depression_female_`age'"
        local graph_title "Female depression, G2012 cohort"
        local cell_title "`variant_title', ages `age_label'"
        local spec_id "DID_016_`variant_file'_depression_female_age`age'_threshold75_g2012_fullpre"

        quietly count
        local analysis_obs = r(N)

        quietly summarize age_start, meanonly
        local age_start_val = r(min)
        quietly summarize age_end, meanonly
        local age_end_val = r(max)

        egen byte sample_country_tag = tag(country_id)
        egen byte treated_country_tag = tag(country_id) if ///
            g_persist_period > 0 & g_persist_period < .
        egen byte target_country_tag = tag(country_id) if ///
            g_persist_period == `target_cohort'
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
                                ("`spec_id'") ///
                                ("`variant_label'") ///
                                ("`graph_id'") ///
                                ("`graph_title'") ///
                                ("`cell_title'") ///
                                ("depression") ///
                                ("female") ///
                                ("`age'") ///
                                (`age_start_val') ///
                                (`age_end_val') ///
                                (`threshold') ///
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

        post `summary_post' ///
            ("`spec_id'") ///
            ("`variant_label'") ///
            ("`graph_id'") ///
            ("`graph_title'") ///
            ("`cell_title'") ///
            ("depression") ///
            ("female") ///
            ("`age'") ///
            (`age_start_val') ///
            (`age_end_val') ///
            (`threshold') ///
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

postclose `event_post'
postclose `summary_post'

use "`event_dta'", clear
sort sample_variant age_start calendar_period
save "$regression_exports/did_016_g2012_fullpre_jointdrop_event_female_depression.dta", replace
export delimited using "$regression_exports/did_016_g2012_fullpre_jointdrop_event_female_depression.csv", replace
export delimited using "$tables/did_016_g2012_fullpre_jointdrop_event_female_depression.csv", replace

use "`summary_dta'", clear
sort sample_variant age_start
save "$regression_exports/did_016_g2012_fullpre_jointdrop_event_female_depression_summary.dta", replace
export delimited using "$regression_exports/did_016_g2012_fullpre_jointdrop_event_female_depression_summary.csv", replace
export delimited using "$tables/did_016_g2012_fullpre_jointdrop_event_female_depression_summary.csv", replace

*******************************************************
* 5. Draw full-pre-period G2012 cohort graphs
*******************************************************

use "$regression_exports/did_016_g2012_fullpre_jointdrop_event_female_depression.dta", clear
keep if inrange(event_time, `graph_window_min', `graph_window_max')
drop if missing(event_time)

capture graph drop _all
levelsof graph_id, local(graph_ids)

foreach gid of local graph_ids {
    preserve
    keep if graph_id == "`gid'"
    count
    local graph_n = r(N)

    if `graph_n' > 0 {
        sort event_time
        local this_title = cell_title[1]

        twoway ///
            (rcap ci95_low ci95_high event_time, lcolor(gs10)) ///
            (connected beta event_time, lcolor(navy) mcolor(navy) msymbol(O) msize(small)), ///
            yline(0, lpattern(dash) lcolor(gs8)) ///
            xline(0, lpattern(shortdash) lcolor(maroon)) ///
            xlabel(`graph_window_min'(2)`graph_window_max', labsize(small)) ///
            ylabel(, labsize(small) angle(horizontal)) ///
            xtitle("Event time in years", size(small)) ///
            ytitle("ATT(g,t), percentage points", size(small)) ///
            title("`this_title'", size(medsmall)) ///
            subtitle("G2012 cohort; threshold 75; full pre-period", size(small)) ///
            legend(off) ///
            graphregion(color(white)) ///
            plotregion(color(white))

        graph save "$figures/did_016_g2012_fullpre_`gid'.gph", replace
        graph export "$figures/did_016_g2012_fullpre_`gid'.png", replace width(1600)
        graph export "$figures/did_016_g2012_fullpre_`gid'.pdf", replace
    }

    restore
}

capture graph combine ///
    "$figures/did_016_g2012_fullpre_full_sample_depression_female_25_29.gph" ///
    "$figures/did_016_g2012_fullpre_full_sample_depression_female_30_34.gph" ///
    "$figures/did_016_g2012_fullpre_full_sample_depression_female_35_39.gph", ///
    rows(1) xcommon ycommon imargin(tiny) ///
    graphregion(color(white)) ///
    title("Female depression, G2012 cohort", size(medium)) ///
    subtitle("Full sample; threshold-75 full-pre-period event studies", size(small))
if _rc == 0 {
    graph export "$figures/did_016_g2012_fullpre_full_sample_female_depression_combined.png", replace width(2400)
    graph export "$figures/did_016_g2012_fullpre_full_sample_female_depression_combined.pdf", replace
}

capture graph combine ///
    "$figures/did_016_g2012_fullpre_drop_irn_sdn_zwe_depression_female_25_29.gph" ///
    "$figures/did_016_g2012_fullpre_drop_irn_sdn_zwe_depression_female_30_34.gph" ///
    "$figures/did_016_g2012_fullpre_drop_irn_sdn_zwe_depression_female_35_39.gph", ///
    rows(1) xcommon ycommon imargin(tiny) ///
    graphregion(color(white)) ///
    title("Female depression, G2012 cohort", size(medium)) ///
    subtitle("Drop Iran, Sudan, Zimbabwe; threshold-75 full-pre-period event studies", size(small))
if _rc == 0 {
    graph export "$figures/did_016_g2012_fullpre_drop_irn_sdn_zwe_female_depression_combined.png", replace width(2400)
    graph export "$figures/did_016_g2012_fullpre_drop_irn_sdn_zwe_female_depression_combined.pdf", replace
}

di as result "DID_016 full-pre-period/joint-drop tables saved to:"
di as result "  $tables/did_016_g2012_fullpre_jointdrop_event_female_depression.csv"
di as result "  $tables/did_016_g2012_fullpre_jointdrop_event_female_depression_summary.csv"
di as result "DID_016 figures saved to:"
di as result "  $figures/did_016_g2012_fullpre_*.png"
di as text "Finished: $S_DATE $S_TIME"

log close

