* Master replication do-file
* Run from the root of the replication package.

version 17
clear all
set more off
capture log close _all

capture confirm file "code/stata/00_setup.do"
if _rc {
    di as error "Please change Stata's working directory to the replication package root before running this file."
    exit 601
}

do "code/stata/00_setup.do"

capture confirm file "$data_analysis/analysis_panel_long.dta"
if _rc {
    capture confirm file "$data_analysis/analysis_panel_long.csv"
    if !_rc {
        do "$code/03_import_analysis_panel.do"
    }
    else {
        di as error "Missing data/analysis/analysis_panel_long.dta or .csv."
        di as error "Run the Python cleaning pipeline or place the analysis panel in data/analysis/ first."
        exit 601
    }
}

do "$code/20_twfe_continuous_mobile.do"
do "$code/21_twfe_mobile_post_interactions.do"
do "$code/22_twfe_age_sex_continuous_mobile.do"
do "$code/23_twfe_biennial_continuous_mobile.do"
do "$code/24_twfe_depression_incidence_mobile.do"
do "$code/25_twfe_alternative_exposures.do"
do "$code/26_twfe_joint_exposures.do"
do "$code/27_twfe_placebo_outcomes_mobile.do"
do "$code/28_twfe_statcounter_facebook_pilot.do"

do "$code/30_did_treatment_timing_audit.do"
do "$code/31_did_staggered_mobile100_persist.do"
do "$code/32_did_age_sex_mobile100_persist.do"
do "$code/33_did_age_sex_mobile100_persist_2000_2019.do"
do "$code/34_did_biennial_age_sex_mobile100_persist_2000_2019.do"
do "$code/35_did_cohort_era_heterogeneity.do"
do "$code/36_did_cohort_support_influence_audit.do"
do "$code/37_did_threshold_support_targeted_female_depression.do"
do "$code/38_did_threshold75_g2012_influence_audit.do"
do "$code/39_did_threshold75_g2012_context_risk_jointdrop.do"
do "$code/40_did_threshold75_g2012_placebo_outcomes.do"
do "$code/41_did_threshold75_g2012_anxiety_female_25_39.do"
do "$code/42_did_threshold75_g2012_male_both_primary.do"
do "$code/43_did_threshold75_g2012_selected_event_studies.do"
do "$code/44_did_threshold75_g2012_cohort_event_female_depression.do"
do "$code/45_did_threshold75_g2012_fullpre_jointdrop_female_depression.do"
do "$code/46_did_ict_treatment_timing_audit.do"
do "$code/47_did_ict_g2012_female_depression_comparison.do"
do "$code/48_did_mobile75_g2012_final_influence_check.do"
do "$code/49_did_statcounter_fb_centered_g2012.do"
do "$code/50_did_cohort_landscape_clean.do"

di as result "Replication run complete. Review generated files in outputs/."

