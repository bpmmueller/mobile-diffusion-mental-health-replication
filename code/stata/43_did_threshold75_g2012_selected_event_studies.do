* Social media, smartphones, and mental health
* DID_014: selected threshold-75 G2012 event-study graphs
* Created: 2026-06-19
*
* Scope:
* - Follow-up to DID_008 through DID_013.
* - Threshold: first year of two consecutive years with mobile subscriptions >= 75.
* - Aggregate event-study graphs for selected depression, anxiety, and placebo cells.
* - Window: biennial 2000-2019 panel.
* - Full sample only; the Iran/Sudan/Zimbabwe joint-drop check is documented in DID_010.
* - `estat event` reports dynamic ATT estimates across all treatment cohorts.
*
* This script writes event-study tables and graphs for the user to run locally in Stata.
* It does not interpret results.

version 17
clear all
set more off
set linesize 255
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/43_did_threshold75_g2012_selected_event_studies.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"
local threshold 75
local target_cohort 2012
local min_year 2000
local max_year 2019
local age_levels 25_29 30_34 35_39
local window_min -6
local window_max 6

capture confirm file "`panel_dta'"
if _rc {
    di as error "Analysis panel Stata file not found: `panel_dta'"
    di as error "Run code/stata/03_import_analysis_panel.do first, or rebuild the analysis panel."
    exit 601
}

di as text "DID_014: selected threshold-75 G2012 event-study graphs"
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

keep if inlist(cause_std, "depression", "anxiety", "schizophrenia", "unintentional_injuries")
keep if measure_std == "prevalence"
keep if metric_std == "percent"
keep if inlist(sex_std, "female", "both")
keep if inlist(age_std, "25_29", "30_34", "35_39")
keep if inrange(year, `min_year', `max_year')
drop if missing(iso3) | missing(year)

merge m:1 iso3 using "`treatment_timing'", keep(match) nogen

gen double outcome_pp = val * 100
label var outcome_pp "GBD prevalence, percentage points"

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
label var sample_did "DID_014 threshold-75 selected event-study sample"

gen byte pre_for_g = sample_did == 1 & period_start == g_persist_period - 2 ///
    & g_persist_period > 0 & g_persist_period < .
gen byte post_at_g = sample_did == 1 & period_start == g_persist_period ///
    & g_persist_period > 0 & g_persist_period < .
bysort cause_std sex_std age_std iso3: egen has_pre_g = max(pre_for_g)
bysort cause_std sex_std age_std iso3: egen has_post_g = max(post_at_g)
gen byte first_att_support = has_pre_g == 1 & has_post_g == 1 ///
    & g_persist_period == `target_cohort'

compress

tempfile did_base
save "`did_base'", replace

*******************************************************
* 3. Estimate event studies and export event tables
*******************************************************

tempname event_post summary_post
tempfile event_dta summary_dta

postfile `event_post' ///
    str110 spec_id ///
    str40 graph_group ///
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
    int event_time ///
    str24 effect_type ///
    str24 effect_label ///
    double beta ///
    double se ///
    double ci95_low ///
    double ci95_high ///
    double p ///
    using "`event_dta'", replace

postfile `summary_post' ///
    str110 spec_id ///
    str40 graph_group ///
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
    double pre_avg_beta ///
    double pre_avg_p ///
    double post_avg_beta ///
    double post_avg_p ///
    int csdid_return_code ///
    int event_return_code ///
    using "`summary_dta'", replace

foreach outcome in depression anxiety schizophrenia unintentional_injuries {
    foreach sex in female both {
        local graph_group ""
        local graph_title ""

        if "`outcome'" == "depression" & "`sex'" == "female" {
            local graph_group "female_depression_main"
            local graph_title "Female depression"
        }
        if "`outcome'" == "depression" & "`sex'" == "both" {
            local graph_group "both_depression_support"
            local graph_title "Depression, both sexes"
        }
        if "`outcome'" == "anxiety" & "`sex'" == "female" {
            local graph_group "female_anxiety_contrast"
            local graph_title "Female anxiety"
        }
        if "`outcome'" == "schizophrenia" & "`sex'" == "female" {
            local graph_group "female_schizophrenia_placebo"
            local graph_title "Female schizophrenia placebo"
        }
        if "`outcome'" == "unintentional_injuries" & "`sex'" == "female" {
            local graph_group "female_unintentional_injuries_placebo"
            local graph_title "Female unintentional injuries placebo"
        }

        if "`graph_group'" == "" {
            continue
        }

        foreach age of local age_levels {
            use "`did_base'", clear
            keep if cause_std == "`outcome'"
            keep if sex_std == "`sex'"
            keep if age_std == "`age'"
            keep if sample_did == 1

            local age_label = subinstr("`age'", "_", "-", .)
            local graph_id "`outcome'_`sex'_`age'"
            local cell_title "`graph_title', ages `age_label'"
            local spec_id "DID_014_`outcome'_`sex'_age`age'_threshold75_g2012_event"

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
            local event_rc = .
            local pre_avg_beta = .
            local pre_avg_p = .
            local post_avg_beta = .
            local post_avg_p = .

            if `analysis_countries' >= 10 & `effective_target_countries' >= 2 {
                capture noisily csdid outcome_pp ln_gdp_pc_ppp_2021, ///
                    ivar(country_id) time(period_start) gvar(g_persist_period) ///
                    notyet method(dripw)
                local csdid_rc = _rc

                if `csdid_rc' == 0 {
                    capture noisily estat event, window(`window_min' `window_max')
                    local event_rc = _rc

                    if `event_rc' == 0 {
                        matrix M_event = r(table)
                        local event_cols : colnames M_event

                        forvalues j = 1/`=colsof(M_event)' {
                            local effect_label : word `j' of `event_cols'
                            local effect_type "event"
                            local event_time = .
                            local effect_lower = lower("`effect_label'")

                            if "`effect_lower'" == "pre_avg" {
                                local effect_type "pre_avg"
                            }
                            else if "`effect_lower'" == "post_avg" {
                                local effect_type "post_avg"
                            }
                            else if substr("`effect_label'", 1, 2) == "Tm" {
                                local event_time = -real(substr("`effect_label'", 3, .))
                            }
                            else if substr("`effect_label'", 1, 2) == "Tp" {
                                local event_time = real(substr("`effect_label'", 3, .))
                            }

                            local beta = M_event[1, `j']
                            local se = M_event[2, `j']
                            local p_value = M_event[4, `j']
                            local ci95_low = M_event[5, `j']
                            local ci95_high = M_event[6, `j']

                            if "`effect_type'" == "pre_avg" {
                                local pre_avg_beta = `beta'
                                local pre_avg_p = `p_value'
                            }
                            if "`effect_type'" == "post_avg" {
                                local post_avg_beta = `beta'
                                local post_avg_p = `p_value'
                            }

                            post `event_post' ///
                                ("`spec_id'") ///
                                ("`graph_group'") ///
                                ("`graph_id'") ///
                                ("`graph_title'") ///
                                ("`cell_title'") ///
                                ("`outcome'") ///
                                ("`sex'") ///
                                ("`age'") ///
                                (`age_start_val') ///
                                (`age_end_val') ///
                                (`threshold') ///
                                (`target_cohort') ///
                                (`event_time') ///
                                ("`effect_type'") ///
                                ("`effect_label'") ///
                                (`beta') ///
                                (`se') ///
                                (`ci95_low') ///
                                (`ci95_high') ///
                                (`p_value')
                        }
                    }
                }
            }

            post `summary_post' ///
                ("`spec_id'") ///
                ("`graph_group'") ///
                ("`graph_id'") ///
                ("`graph_title'") ///
                ("`cell_title'") ///
                ("`outcome'") ///
                ("`sex'") ///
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
                (`pre_avg_beta') ///
                (`pre_avg_p') ///
                (`post_avg_beta') ///
                (`post_avg_p') ///
                (`csdid_rc') ///
                (`event_rc')
        }
    }
}

postclose `event_post'
postclose `summary_post'

use "`event_dta'", clear
sort graph_group graph_id effect_type event_time
save "$regression_exports/did_014_selected_event_studies.dta", replace
export delimited using "$regression_exports/did_014_selected_event_studies.csv", replace
export delimited using "$tables/did_014_selected_event_studies.csv", replace

use "`summary_dta'", clear
sort graph_group graph_id
save "$regression_exports/did_014_selected_event_studies_summary.dta", replace
export delimited using "$regression_exports/did_014_selected_event_studies_summary.csv", replace
export delimited using "$tables/did_014_selected_event_studies_summary.csv", replace

*******************************************************
* 4. Draw individual event-study graphs
*******************************************************

use "$regression_exports/did_014_selected_event_studies.dta", clear
keep if effect_type == "event"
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
            xlabel(`window_min'(2)`window_max', labsize(small)) ///
            ylabel(, labsize(small) angle(horizontal)) ///
            xtitle("Event time in years", size(small)) ///
            ytitle("ATT, percentage points", size(small)) ///
            title("`this_title'", size(medsmall)) ///
            subtitle("Threshold 75; all cohorts; two-year panel", size(small)) ///
            legend(off) ///
            graphregion(color(white)) ///
            plotregion(color(white))

        graph save "$figures/did_014_event_`gid'.gph", replace
        graph export "$figures/did_014_event_`gid'.png", replace width(1600)
        graph export "$figures/did_014_event_`gid'.pdf", replace
    }

    restore
}

*******************************************************
* 5. Draw combined age-panel graphs
*******************************************************

capture graph combine ///
    "$figures/did_014_event_depression_female_25_29.gph" ///
    "$figures/did_014_event_depression_female_30_34.gph" ///
    "$figures/did_014_event_depression_female_35_39.gph", ///
    rows(1) xcommon ycommon imargin(tiny) ///
    graphregion(color(white)) ///
    title("Female depression", size(medium)) ///
    subtitle("All-cohort threshold-75 event studies, ages 25-39", size(small))
if _rc == 0 {
    graph export "$figures/did_014_event_female_depression_combined.png", replace width(2400)
    graph export "$figures/did_014_event_female_depression_combined.pdf", replace
}

capture graph combine ///
    "$figures/did_014_event_depression_both_25_29.gph" ///
    "$figures/did_014_event_depression_both_30_34.gph" ///
    "$figures/did_014_event_depression_both_35_39.gph", ///
    rows(1) xcommon ycommon imargin(tiny) ///
    graphregion(color(white)) ///
    title("Depression, both sexes", size(medium)) ///
    subtitle("All-cohort threshold-75 event studies, ages 25-39", size(small))
if _rc == 0 {
    graph export "$figures/did_014_event_both_depression_combined.png", replace width(2400)
    graph export "$figures/did_014_event_both_depression_combined.pdf", replace
}

capture graph combine ///
    "$figures/did_014_event_anxiety_female_25_29.gph" ///
    "$figures/did_014_event_anxiety_female_30_34.gph" ///
    "$figures/did_014_event_anxiety_female_35_39.gph", ///
    rows(1) xcommon ycommon imargin(tiny) ///
    graphregion(color(white)) ///
    title("Female anxiety", size(medium)) ///
    subtitle("All-cohort threshold-75 event studies, ages 25-39", size(small))
if _rc == 0 {
    graph export "$figures/did_014_event_female_anxiety_combined.png", replace width(2400)
    graph export "$figures/did_014_event_female_anxiety_combined.pdf", replace
}

capture graph combine ///
    "$figures/did_014_event_schizophrenia_female_25_29.gph" ///
    "$figures/did_014_event_schizophrenia_female_30_34.gph" ///
    "$figures/did_014_event_schizophrenia_female_35_39.gph", ///
    rows(1) xcommon ycommon imargin(tiny) ///
    graphregion(color(white)) ///
    title("Female schizophrenia placebo", size(medium)) ///
    subtitle("All-cohort threshold-75 event studies, ages 25-39", size(small))
if _rc == 0 {
    graph export "$figures/did_014_event_female_schizophrenia_combined.png", replace width(2400)
    graph export "$figures/did_014_event_female_schizophrenia_combined.pdf", replace
}

capture graph combine ///
    "$figures/did_014_event_unintentional_injuries_female_25_29.gph" ///
    "$figures/did_014_event_unintentional_injuries_female_30_34.gph" ///
    "$figures/did_014_event_unintentional_injuries_female_35_39.gph", ///
    rows(1) xcommon ycommon imargin(tiny) ///
    graphregion(color(white)) ///
    title("Female unintentional injuries placebo", size(medium)) ///
    subtitle("All-cohort threshold-75 event studies, ages 25-39", size(small))
if _rc == 0 {
    graph export "$figures/did_014_event_female_unintentional_injuries_combined.png", replace width(2400)
    graph export "$figures/did_014_event_female_unintentional_injuries_combined.pdf", replace
}

di as result "DID_014 event-study tables saved to:"
di as result "  $tables/did_014_selected_event_studies.csv"
di as result "  $tables/did_014_selected_event_studies_summary.csv"
di as result "DID_014 figures saved to:"
di as result "  $figures/did_014_event_*.png"
di as text "Finished: $S_DATE $S_TIME"

log close

