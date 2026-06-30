* Social media, smartphones, and mental health
* TWFE_006: alternative ICT exposures for primary outcomes
* Created: 2026-06-17
*
* Scope:
* - Primary outcomes: depression prevalence and anxiety prevalence.
* - Benchmark sample: all ages, both sexes.
* - Windows: 2000-2019 and 2005-2019.
* - Exposures: mobile subscriptions, internet users, fixed broadband.
* - Sample modes: own exposure sample and common exposure sample.
* - Control: log GDP per capita PPP, constant 2021 international dollars.
* - Fixed effects: country/entity and year.
* - Standard errors: clustered by country/entity.
*
* This script writes code outputs for the user to run locally in Stata.
* It does not interpret results.

version 17
clear all
set more off
set linesize 255
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/25_twfe_alternative_exposures.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"

capture confirm file "`panel_dta'"
if _rc {
    di as error "Analysis panel Stata file not found: `panel_dta'"
    di as error "Run code/stata/03_import_analysis_panel.do first, or rebuild the analysis panel."
    exit 601
}

use "`panel_dta'", clear

* Keep only the TWFE_006 primary benchmark outcome sample.
keep if inlist(cause_std, "depression", "anxiety")
keep if measure_std == "prevalence"
keep if metric_std == "percent"
keep if age_std == "all_ages"
keep if sex_std == "both"

gen double outcome_pp = val * 100
label var outcome_pp "GBD outcome, percentage points"

encode iso3, gen(country_id)
label var country_id "Country/entity numeric id from ISO3"

compress

tempname results samples exclusions
tempfile results_dta samples_dta exclusions_dta

postfile `results' ///
    str100 spec_id ///
    str20 outcome ///
    str20 measure ///
    str20 age_group ///
    str12 sex ///
    str20 window ///
    str20 sample_mode ///
    str20 exposure_key ///
    str40 exposure_var ///
    str80 exposure_label ///
    int year_min ///
    int year_max ///
    int n_obs ///
    int n_countries ///
    double beta_exposure ///
    double se_exposure ///
    double p_exposure ///
    double ci95_low_exposure ///
    double ci95_high_exposure ///
    double beta_exposure_per10 ///
    double se_exposure_per10 ///
    double ci95_low_exposure_per10 ///
    double ci95_high_exposure_per10 ///
    double beta_exposure_per100 ///
    double se_exposure_per100 ///
    double ci95_low_exposure_per100 ///
    double ci95_high_exposure_per100 ///
    double beta_exposure_per_sd ///
    double se_exposure_per_sd ///
    double ci95_low_exposure_per_sd ///
    double ci95_high_exposure_per_sd ///
    double beta_lngdp ///
    double se_lngdp ///
    double p_lngdp ///
    double r2 ///
    double r2_within ///
    double mean_outcome_pp ///
    double mean_exposure ///
    double sd_exposure ///
    byte significant_5pct ///
    using "`results_dta'", replace

postfile `samples' ///
    str100 spec_id ///
    str20 outcome ///
    str20 measure ///
    str20 age_group ///
    str12 sex ///
    str20 window ///
    str20 sample_mode ///
    str20 exposure_key ///
    str40 exposure_var ///
    int year_min ///
    int year_max ///
    int candidate_obs ///
    int candidate_countries ///
    int missing_outcome_obs ///
    int missing_exposure_obs ///
    int missing_any_exposure_obs ///
    int missing_gdp_obs ///
    int missing_exposure_or_gdp_obs ///
    int missing_common_exp_gdp_obs ///
    int analysis_obs ///
    int analysis_countries ///
    using "`samples_dta'", replace

postfile `exclusions' ///
    str100 spec_id ///
    str20 outcome ///
    str20 window ///
    str20 sample_mode ///
    str20 exposure_key ///
    str3 iso3 ///
    str80 canonical_country ///
    str60 reason ///
    using "`exclusions_dta'", replace

local outcomes depression anxiety
local windows era_2000_2019 era_2005_2019
local sample_modes own_sample common_sample
local exposures mobile internet broadband

foreach outcome of local outcomes {
    foreach window of local windows {

        if "`window'" == "era_2000_2019" {
            local ymin = 2000
            local ymax = 2019
        }
        else if "`window'" == "era_2005_2019" {
            local ymin = 2005
            local ymax = 2019
        }
        else {
            di as error "Unknown window: `window'"
            exit 198
        }

        foreach sample_mode of local sample_modes {
            foreach exposure of local exposures {

                if "`exposure'" == "mobile" {
                    local exposure_var "mobile_cell_subs_per100"
                    local exposure_label "Mobile cellular subscriptions per 100 people"
                }
                else if "`exposure'" == "internet" {
                    local exposure_var "internet_users_pct"
                    local exposure_label "Individuals using Internet (% population)"
                }
                else if "`exposure'" == "broadband" {
                    local exposure_var "fixed_broadband_subs_per100"
                    local exposure_label "Fixed broadband subscriptions per 100 people"
                }
                else {
                    di as error "Unknown exposure: `exposure'"
                    exit 198
                }

                local spec_id "TWFE_006_`outcome'_`exposure'_`sample_mode'_`window'"

                di as text "------------------------------------------------------------"
                di as text "Running `spec_id'"
                di as text "Outcome: `outcome'; exposure: `exposure_var'; sample: `sample_mode'; years: `ymin'-`ymax'"

                preserve
                    keep if cause_std == "`outcome'"
                    keep if inrange(year, `ymin', `ymax')

                    quietly count
                    local candidate_obs = r(N)

                    quietly levelsof iso3 if !missing(iso3), local(candidate_country_list)
                    local candidate_countries : word count `candidate_country_list'

                    quietly count if missing(outcome_pp)
                    local missing_outcome_obs = r(N)

                    quietly count if missing(`exposure_var')
                    local missing_exposure_obs = r(N)

                    quietly count if missing(mobile_cell_subs_per100) | missing(internet_users_pct) | missing(fixed_broadband_subs_per100)
                    local missing_any_exposure_obs = r(N)

                    quietly count if missing(ln_gdp_pc_ppp_2021)
                    local missing_gdp_obs = r(N)

                    quietly count if missing(`exposure_var') | missing(ln_gdp_pc_ppp_2021)
                    local missing_exposure_or_gdp_obs = r(N)

                    quietly count if missing(mobile_cell_subs_per100) | missing(internet_users_pct) | missing(fixed_broadband_subs_per100) | missing(ln_gdp_pc_ppp_2021)
                    local missing_common_exp_gdp_obs = r(N)

                    if "`sample_mode'" == "own_sample" {
                        gen byte usable = !missing(outcome_pp, `exposure_var', ln_gdp_pc_ppp_2021, country_id, year)
                    }
                    else if "`sample_mode'" == "common_sample" {
                        gen byte usable = !missing(outcome_pp, mobile_cell_subs_per100, internet_users_pct, fixed_broadband_subs_per100, ln_gdp_pc_ppp_2021, country_id, year)
                    }
                    else {
                        di as error "Unknown sample mode: `sample_mode'"
                        exit 198
                    }

                    bysort iso3: egen byte any_usable_country = max(usable)
                    bysort iso3: egen nonmiss_target_exposure_country = total(!missing(`exposure_var'))
                    bysort iso3: egen nonmiss_mobile_country = total(!missing(mobile_cell_subs_per100))
                    bysort iso3: egen nonmiss_internet_country = total(!missing(internet_users_pct))
                    bysort iso3: egen nonmiss_broadband_country = total(!missing(fixed_broadband_subs_per100))
                    bysort iso3: egen nonmiss_gdp_country = total(!missing(ln_gdp_pc_ppp_2021))
                    bysort iso3: gen byte first_country_row = _n == 1

                    forvalues i = 1/`=_N' {
                        if first_country_row[`i'] == 1 & any_usable_country[`i'] == 0 {
                            local excl_iso = iso3[`i']
                            local excl_country = canonical_country[`i']
                            local excl_reason "no_usable_rows"

                            if "`sample_mode'" == "own_sample" {
                                if nonmiss_target_exposure_country[`i'] == 0 & nonmiss_gdp_country[`i'] == 0 {
                                    local excl_reason "no_nonmissing_exposure_or_gdp"
                                }
                                else if nonmiss_target_exposure_country[`i'] == 0 {
                                    local excl_reason "no_nonmissing_exposure"
                                }
                                else if nonmiss_gdp_country[`i'] == 0 {
                                    local excl_reason "no_nonmissing_gdp"
                                }
                            }
                            else if "`sample_mode'" == "common_sample" {
                                if nonmiss_mobile_country[`i'] == 0 | nonmiss_internet_country[`i'] == 0 | nonmiss_broadband_country[`i'] == 0 {
                                    local excl_reason "no_nonmissing_common_exposure"
                                }
                                if nonmiss_gdp_country[`i'] == 0 {
                                    local excl_reason "no_nonmissing_gdp"
                                }
                            }

                            post `exclusions' ///
                                ("`spec_id'") ///
                                ("`outcome'") ///
                                ("`window'") ///
                                ("`sample_mode'") ///
                                ("`exposure'") ///
                                ("`excl_iso'") ///
                                ("`excl_country'") ///
                                ("`excl_reason'")
                        }
                    }

                    keep if usable == 1

                    quietly count
                    local analysis_obs = r(N)

                    quietly levelsof iso3 if !missing(iso3), local(analysis_country_list)
                    local analysis_countries : word count `analysis_country_list'

                    post `samples' ///
                        ("`spec_id'") ///
                        ("`outcome'") ///
                        ("prevalence") ///
                        ("all_ages") ///
                        ("both") ///
                        ("`window'") ///
                        ("`sample_mode'") ///
                        ("`exposure'") ///
                        ("`exposure_var'") ///
                        (`ymin') ///
                        (`ymax') ///
                        (`candidate_obs') ///
                        (`candidate_countries') ///
                        (`missing_outcome_obs') ///
                        (`missing_exposure_obs') ///
                        (`missing_any_exposure_obs') ///
                        (`missing_gdp_obs') ///
                        (`missing_exposure_or_gdp_obs') ///
                        (`missing_common_exp_gdp_obs') ///
                        (`analysis_obs') ///
                        (`analysis_countries')

                    if `analysis_obs' == 0 | `analysis_countries' < 2 {
                        di as error "Skipping `spec_id': insufficient observations or countries."
                        post `results' ///
                            ("`spec_id'") ///
                            ("`outcome'") ///
                            ("prevalence") ///
                            ("all_ages") ///
                            ("both") ///
                            ("`window'") ///
                            ("`sample_mode'") ///
                            ("`exposure'") ///
                            ("`exposure_var'") ///
                            ("`exposure_label'") ///
                            (`ymin') ///
                            (`ymax') ///
                            (`analysis_obs') ///
                            (`analysis_countries') ///
                            (.) (.) (.) (.) (.) ///
                            (.) (.) (.) (.) ///
                            (.) (.) (.) (.) ///
                            (.) (.) (.) (.) ///
                            (.) (.) (.) (.) (.) ///
                            (.) (.) (.) (0)
                        restore
                        continue
                    }

                    quietly summarize outcome_pp
                    local mean_outcome_pp = r(mean)

                    quietly summarize `exposure_var'
                    local mean_exposure = r(mean)
                    local sd_exposure = r(sd)

                    capture noisily reghdfe outcome_pp `exposure_var' ln_gdp_pc_ppp_2021, ///
                        absorb(country_id year) vce(cluster country_id)

                    if _rc {
                        di as error "Regression failed for `spec_id'; posting missing results."
                        post `results' ///
                            ("`spec_id'") ///
                            ("`outcome'") ///
                            ("prevalence") ///
                            ("all_ages") ///
                            ("both") ///
                            ("`window'") ///
                            ("`sample_mode'") ///
                            ("`exposure'") ///
                            ("`exposure_var'") ///
                            ("`exposure_label'") ///
                            (`ymin') ///
                            (`ymax') ///
                            (`analysis_obs') ///
                            (`analysis_countries') ///
                            (.) (.) (.) (.) (.) ///
                            (.) (.) (.) (.) ///
                            (.) (.) (.) (.) ///
                            (.) (.) (.) (.) ///
                            (.) (.) (.) (.) (.) ///
                            (`mean_outcome_pp') (`mean_exposure') (`sd_exposure') (0)
                        restore
                        continue
                    }

                    local n_obs = e(N)

                    local beta_exposure = _b[`exposure_var']
                    local se_exposure = _se[`exposure_var']
                    local p_exposure = 2 * ttail(e(df_r), abs(`beta_exposure' / `se_exposure'))
                    local ci95_low_exposure = `beta_exposure' - invttail(e(df_r), 0.025) * `se_exposure'
                    local ci95_high_exposure = `beta_exposure' + invttail(e(df_r), 0.025) * `se_exposure'

                    local beta_exposure_per10 = 10 * `beta_exposure'
                    local se_exposure_per10 = 10 * `se_exposure'
                    local ci95_low_exposure_per10 = 10 * `ci95_low_exposure'
                    local ci95_high_exposure_per10 = 10 * `ci95_high_exposure'

                    local beta_exposure_per100 = 100 * `beta_exposure'
                    local se_exposure_per100 = 100 * `se_exposure'
                    local ci95_low_exposure_per100 = 100 * `ci95_low_exposure'
                    local ci95_high_exposure_per100 = 100 * `ci95_high_exposure'

                    local beta_exposure_per_sd = `sd_exposure' * `beta_exposure'
                    local se_exposure_per_sd = `sd_exposure' * `se_exposure'
                    local ci95_low_exposure_per_sd = `sd_exposure' * `ci95_low_exposure'
                    local ci95_high_exposure_per_sd = `sd_exposure' * `ci95_high_exposure'

                    local beta_lngdp = _b[ln_gdp_pc_ppp_2021]
                    local se_lngdp = _se[ln_gdp_pc_ppp_2021]
                    local p_lngdp = 2 * ttail(e(df_r), abs(`beta_lngdp' / `se_lngdp'))

                    local r2 = e(r2)
                    local r2_within = e(r2_within)
                    local significant_5pct = (`p_exposure' < 0.05)

                    post `results' ///
                        ("`spec_id'") ///
                        ("`outcome'") ///
                        ("prevalence") ///
                        ("all_ages") ///
                        ("both") ///
                        ("`window'") ///
                        ("`sample_mode'") ///
                        ("`exposure'") ///
                        ("`exposure_var'") ///
                        ("`exposure_label'") ///
                        (`ymin') ///
                        (`ymax') ///
                        (`n_obs') ///
                        (`analysis_countries') ///
                        (`beta_exposure') ///
                        (`se_exposure') ///
                        (`p_exposure') ///
                        (`ci95_low_exposure') ///
                        (`ci95_high_exposure') ///
                        (`beta_exposure_per10') ///
                        (`se_exposure_per10') ///
                        (`ci95_low_exposure_per10') ///
                        (`ci95_high_exposure_per10') ///
                        (`beta_exposure_per100') ///
                        (`se_exposure_per100') ///
                        (`ci95_low_exposure_per100') ///
                        (`ci95_high_exposure_per100') ///
                        (`beta_exposure_per_sd') ///
                        (`se_exposure_per_sd') ///
                        (`ci95_low_exposure_per_sd') ///
                        (`ci95_high_exposure_per_sd') ///
                        (`beta_lngdp') ///
                        (`se_lngdp') ///
                        (`p_lngdp') ///
                        (`r2') ///
                        (`r2_within') ///
                        (`mean_outcome_pp') ///
                        (`mean_exposure') ///
                        (`sd_exposure') ///
                        (`significant_5pct')
                restore
            }
        }
    }
}

postclose `results'
postclose `samples'
postclose `exclusions'

di as text "------------------------------------------------------------"
di as text "Writing TWFE_006 exports"

use "`results_dta'", clear
order spec_id outcome measure age_group sex window sample_mode exposure_key exposure_var exposure_label ///
    year_min year_max n_obs n_countries beta_exposure se_exposure p_exposure ///
    ci95_low_exposure ci95_high_exposure beta_exposure_per10 se_exposure_per10 ///
    ci95_low_exposure_per10 ci95_high_exposure_per10 beta_exposure_per100 ///
    se_exposure_per100 ci95_low_exposure_per100 ci95_high_exposure_per100 ///
    beta_exposure_per_sd se_exposure_per_sd ci95_low_exposure_per_sd ///
    ci95_high_exposure_per_sd beta_lngdp se_lngdp p_lngdp r2 r2_within ///
    mean_outcome_pp mean_exposure sd_exposure significant_5pct
sort outcome window sample_mode exposure_key
export delimited using "$regression_exports/twfe_006_alternative_exposures.csv", replace
export delimited using "$tables/twfe_006_alternative_exposures.csv", replace
save "$regression_exports/twfe_006_alternative_exposures.dta", replace

preserve
    keep if sample_mode == "own_sample"
    export delimited using "$tables/twfe_006_alternative_exposures_own_sample.csv", replace
restore

preserve
    keep if sample_mode == "common_sample"
    export delimited using "$tables/twfe_006_alternative_exposures_common_sample.csv", replace
restore

use "`samples_dta'", clear
order spec_id outcome measure age_group sex window sample_mode exposure_key exposure_var ///
    year_min year_max candidate_obs candidate_countries missing_outcome_obs ///
    missing_exposure_obs missing_any_exposure_obs missing_gdp_obs ///
    missing_exposure_or_gdp_obs missing_common_exp_gdp_obs ///
    analysis_obs analysis_countries
sort outcome window sample_mode exposure_key
export delimited using "$regression_exports/twfe_006_alternative_exposures_sample_counts.csv", replace
export delimited using "$tables/twfe_006_alternative_exposures_sample_counts.csv", replace

use "`exclusions_dta'", clear
sort outcome window sample_mode exposure_key iso3
export delimited using "$regression_exports/twfe_006_alternative_exposures_excluded_countries.csv", replace

di as result "TWFE_006 complete. Review outputs in:"
di as result "  $regression_exports/twfe_006_alternative_exposures.csv"
di as result "  $tables/twfe_006_alternative_exposures.csv"
di as result "  $tables/twfe_006_alternative_exposures_own_sample.csv"
di as result "  $tables/twfe_006_alternative_exposures_common_sample.csv"
di as result "  $regression_exports/twfe_006_alternative_exposures_sample_counts.csv"
di as result "  $regression_exports/twfe_006_alternative_exposures_excluded_countries.csv"

log close

