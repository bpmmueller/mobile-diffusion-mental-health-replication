* Social media, smartphones, and mental health
* TWFE_002: mobile exposure interacted with smartphone-era post cutoffs
* Created: 2026-06-17
*
* Scope:
* - Primary outcomes: depression prevalence and anxiety prevalence.
* - Benchmark sample: all ages, both sexes.
* - Exposure: mobile cellular subscriptions per 100 people.
* - Interactions: mobile x post-2010/2011/2012/2013.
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

log using "$logs/21_twfe_mobile_post_interactions.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"

capture confirm file "`panel_dta'"
if _rc {
    di as error "Analysis panel Stata file not found: `panel_dta'"
    di as error "Run code/stata/03_import_analysis_panel.do first, or rebuild the analysis panel."
    exit 601
}

use "`panel_dta'", clear

* Keep only the TWFE_002 benchmark outcome sample.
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
    str60 spec_id ///
    str20 outcome ///
    str20 measure ///
    str20 age_group ///
    str12 sex ///
    str20 window ///
    int year_min ///
    int year_max ///
    int cutoff_year ///
    int n_obs ///
    int n_countries ///
    int n_obs_pre ///
    int n_obs_post ///
    double beta_mobile_pre ///
    double se_mobile_pre ///
    double p_mobile_pre ///
    double ci95_low_mobile_pre ///
    double ci95_high_mobile_pre ///
    double beta_mobile_change_post ///
    double se_mobile_change_post ///
    double p_mobile_change_post ///
    double ci95_low_mobile_change_post ///
    double ci95_high_mobile_change_post ///
    double beta_mobile_post ///
    double se_mobile_post ///
    double p_mobile_post ///
    double ci95_low_mobile_post ///
    double ci95_high_mobile_post ///
    double beta_lngdp ///
    double se_lngdp ///
    double p_lngdp ///
    double r2 ///
    double r2_within ///
    double mean_outcome_pp ///
    double mean_mobile ///
    double mean_mobile_pre ///
    double mean_mobile_post ///
    using "`results_dta'", replace

postfile `samples' ///
    str60 spec_id ///
    str20 outcome ///
    str20 measure ///
    str20 age_group ///
    str12 sex ///
    str20 window ///
    int year_min ///
    int year_max ///
    int cutoff_year ///
    int candidate_obs ///
    int candidate_countries ///
    int missing_outcome_obs ///
    int missing_mobile_obs ///
    int missing_gdp_obs ///
    int missing_mobile_or_gdp_obs ///
    int analysis_obs ///
    int analysis_countries ///
    int analysis_obs_pre ///
    int analysis_obs_post ///
    using "`samples_dta'", replace

postfile `exclusions' ///
    str60 spec_id ///
    str20 outcome ///
    str20 window ///
    int cutoff_year ///
    str3 iso3 ///
    str80 canonical_country ///
    str50 reason ///
    using "`exclusions_dta'", replace

local outcomes depression anxiety
local windows full_1990_2021 pre_covid_1990_2019 era_2000_2019 era_2005_2019
local cutoffs 2010 2011 2012 2013

foreach outcome of local outcomes {
    foreach window of local windows {

        if "`window'" == "full_1990_2021" {
            local ymin = 1990
            local ymax = 2021
        }
        else if "`window'" == "pre_covid_1990_2019" {
            local ymin = 1990
            local ymax = 2019
        }
        else if "`window'" == "era_2000_2019" {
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

        foreach cutoff of local cutoffs {

            local spec_id "TWFE_002_`outcome'_`window'_post`cutoff'"

            di as text "------------------------------------------------------------"
            di as text "Running `spec_id'"
            di as text "Outcome: `outcome'; years: `ymin'-`ymax'; post cutoff: `cutoff'"

            preserve
                keep if cause_std == "`outcome'"
                keep if inrange(year, `ymin', `ymax')

                gen byte post_cutoff = year >= `cutoff'
                label var post_cutoff "Post-`cutoff' indicator"

                gen double mobile_post = mobile_cell_subs_per100 * post_cutoff
                label var mobile_post "Mobile subscriptions x post-`cutoff'"

                quietly count
                local candidate_obs = r(N)

                quietly levelsof iso3 if !missing(iso3), local(candidate_country_list)
                local candidate_countries : word count `candidate_country_list'

                quietly count if missing(outcome_pp)
                local missing_outcome_obs = r(N)

                quietly count if missing(mobile_cell_subs_per100)
                local missing_mobile_obs = r(N)

                quietly count if missing(ln_gdp_pc_ppp_2021)
                local missing_gdp_obs = r(N)

                quietly count if missing(mobile_cell_subs_per100) | missing(ln_gdp_pc_ppp_2021)
                local missing_mobile_or_gdp_obs = r(N)

                gen byte usable = !missing(outcome_pp, mobile_cell_subs_per100, mobile_post, ln_gdp_pc_ppp_2021, country_id, year)

                bysort iso3: egen byte any_usable_country = max(usable)
                bysort iso3: egen nonmiss_mobile_country = total(!missing(mobile_cell_subs_per100))
                bysort iso3: egen nonmiss_gdp_country = total(!missing(ln_gdp_pc_ppp_2021))
                bysort iso3: gen byte first_country_row = _n == 1

                forvalues i = 1/`=_N' {
                    if first_country_row[`i'] == 1 & any_usable_country[`i'] == 0 {
                        local excl_iso = iso3[`i']
                        local excl_country = canonical_country[`i']
                        local excl_reason "no_usable_rows"

                        if nonmiss_mobile_country[`i'] == 0 & nonmiss_gdp_country[`i'] == 0 {
                            local excl_reason "no_nonmissing_mobile_or_gdp"
                        }
                        else if nonmiss_mobile_country[`i'] == 0 {
                            local excl_reason "no_nonmissing_mobile"
                        }
                        else if nonmiss_gdp_country[`i'] == 0 {
                            local excl_reason "no_nonmissing_gdp"
                        }

                        post `exclusions' ///
                            ("`spec_id'") ///
                            ("`outcome'") ///
                            ("`window'") ///
                            (`cutoff') ///
                            ("`excl_iso'") ///
                            ("`excl_country'") ///
                            ("`excl_reason'")
                    }
                }

                keep if usable == 1

                quietly count
                local analysis_obs = r(N)

                quietly count if post_cutoff == 0
                local analysis_obs_pre = r(N)

                quietly count if post_cutoff == 1
                local analysis_obs_post = r(N)

                quietly levelsof iso3 if !missing(iso3), local(analysis_country_list)
                local analysis_countries : word count `analysis_country_list'

                post `samples' ///
                    ("`spec_id'") ///
                    ("`outcome'") ///
                    ("prevalence") ///
                    ("all_ages") ///
                    ("both") ///
                    ("`window'") ///
                    (`ymin') ///
                    (`ymax') ///
                    (`cutoff') ///
                    (`candidate_obs') ///
                    (`candidate_countries') ///
                    (`missing_outcome_obs') ///
                    (`missing_mobile_obs') ///
                    (`missing_gdp_obs') ///
                    (`missing_mobile_or_gdp_obs') ///
                    (`analysis_obs') ///
                    (`analysis_countries') ///
                    (`analysis_obs_pre') ///
                    (`analysis_obs_post')

                if `analysis_obs' == 0 | `analysis_countries' < 2 | `analysis_obs_pre' == 0 | `analysis_obs_post' == 0 {
                    di as error "Skipping `spec_id': insufficient pre/post observations or countries."
                    post `results' ///
                        ("`spec_id'") ///
                        ("`outcome'") ///
                        ("prevalence") ///
                        ("all_ages") ///
                        ("both") ///
                        ("`window'") ///
                        (`ymin') ///
                        (`ymax') ///
                        (`cutoff') ///
                        (`analysis_obs') ///
                        (`analysis_countries') ///
                        (`analysis_obs_pre') ///
                        (`analysis_obs_post') ///
                        (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.)
                    restore
                    continue
                }

                quietly summarize outcome_pp
                local mean_outcome_pp = r(mean)

                quietly summarize mobile_cell_subs_per100
                local mean_mobile = r(mean)

                quietly summarize mobile_cell_subs_per100 if post_cutoff == 0
                local mean_mobile_pre = r(mean)

                quietly summarize mobile_cell_subs_per100 if post_cutoff == 1
                local mean_mobile_post = r(mean)

                reghdfe outcome_pp mobile_cell_subs_per100 mobile_post ln_gdp_pc_ppp_2021, ///
                    absorb(country_id year) vce(cluster country_id)

                local beta_mobile_pre = _b[mobile_cell_subs_per100]
                local se_mobile_pre = _se[mobile_cell_subs_per100]
                local p_mobile_pre = 2 * ttail(e(df_r), abs(`beta_mobile_pre' / `se_mobile_pre'))
                local ci95_low_mobile_pre = `beta_mobile_pre' - invttail(e(df_r), 0.025) * `se_mobile_pre'
                local ci95_high_mobile_pre = `beta_mobile_pre' + invttail(e(df_r), 0.025) * `se_mobile_pre'

                local beta_mobile_change_post = _b[mobile_post]
                local se_mobile_change_post = _se[mobile_post]
                local p_mobile_change_post = 2 * ttail(e(df_r), abs(`beta_mobile_change_post' / `se_mobile_change_post'))
                local ci95_low_mobile_change_post = `beta_mobile_change_post' - invttail(e(df_r), 0.025) * `se_mobile_change_post'
                local ci95_high_mobile_change_post = `beta_mobile_change_post' + invttail(e(df_r), 0.025) * `se_mobile_change_post'

                matrix V = e(V)
                local row_pre = rownumb(V, "mobile_cell_subs_per100")
                local row_post = rownumb(V, "mobile_post")
                local var_mobile_post = V[`row_pre', `row_pre'] + V[`row_post', `row_post'] + 2 * V[`row_pre', `row_post']
                local beta_mobile_post = `beta_mobile_pre' + `beta_mobile_change_post'
                local se_mobile_post = sqrt(`var_mobile_post')
                local p_mobile_post = 2 * ttail(e(df_r), abs(`beta_mobile_post' / `se_mobile_post'))
                local ci95_low_mobile_post = `beta_mobile_post' - invttail(e(df_r), 0.025) * `se_mobile_post'
                local ci95_high_mobile_post = `beta_mobile_post' + invttail(e(df_r), 0.025) * `se_mobile_post'

                local beta_lngdp = _b[ln_gdp_pc_ppp_2021]
                local se_lngdp = _se[ln_gdp_pc_ppp_2021]
                local p_lngdp = 2 * ttail(e(df_r), abs(`beta_lngdp' / `se_lngdp'))

                local r2 = e(r2)
                local r2_within = e(r2_within)

                post `results' ///
                    ("`spec_id'") ///
                    ("`outcome'") ///
                    ("prevalence") ///
                    ("all_ages") ///
                    ("both") ///
                    ("`window'") ///
                    (`ymin') ///
                    (`ymax') ///
                    (`cutoff') ///
                    (`analysis_obs') ///
                    (`analysis_countries') ///
                    (`analysis_obs_pre') ///
                    (`analysis_obs_post') ///
                    (`beta_mobile_pre') ///
                    (`se_mobile_pre') ///
                    (`p_mobile_pre') ///
                    (`ci95_low_mobile_pre') ///
                    (`ci95_high_mobile_pre') ///
                    (`beta_mobile_change_post') ///
                    (`se_mobile_change_post') ///
                    (`p_mobile_change_post') ///
                    (`ci95_low_mobile_change_post') ///
                    (`ci95_high_mobile_change_post') ///
                    (`beta_mobile_post') ///
                    (`se_mobile_post') ///
                    (`p_mobile_post') ///
                    (`ci95_low_mobile_post') ///
                    (`ci95_high_mobile_post') ///
                    (`beta_lngdp') ///
                    (`se_lngdp') ///
                    (`p_lngdp') ///
                    (`r2') ///
                    (`r2_within') ///
                    (`mean_outcome_pp') ///
                    (`mean_mobile') ///
                    (`mean_mobile_pre') ///
                    (`mean_mobile_post')
            restore
        }
    }
}

postclose `results'
postclose `samples'
postclose `exclusions'

di as text "------------------------------------------------------------"
di as text "Writing TWFE_002 exports"

use "`results_dta'", clear
order spec_id outcome measure age_group sex window year_min year_max cutoff_year n_obs n_countries ///
    n_obs_pre n_obs_post ///
    beta_mobile_pre se_mobile_pre p_mobile_pre ci95_low_mobile_pre ci95_high_mobile_pre ///
    beta_mobile_change_post se_mobile_change_post p_mobile_change_post ci95_low_mobile_change_post ci95_high_mobile_change_post ///
    beta_mobile_post se_mobile_post p_mobile_post ci95_low_mobile_post ci95_high_mobile_post ///
    beta_lngdp se_lngdp p_lngdp r2 r2_within mean_outcome_pp mean_mobile mean_mobile_pre mean_mobile_post
sort outcome window cutoff_year
export delimited using "$regression_exports/twfe_002_mobile_post_interactions.csv", replace
export delimited using "$tables/twfe_002_mobile_post_interactions.csv", replace
save "$regression_exports/twfe_002_mobile_post_interactions.dta", replace

use "`samples_dta'", clear
order spec_id outcome measure age_group sex window year_min year_max cutoff_year candidate_obs candidate_countries ///
    missing_outcome_obs missing_mobile_obs missing_gdp_obs missing_mobile_or_gdp_obs ///
    analysis_obs analysis_countries analysis_obs_pre analysis_obs_post
sort outcome window cutoff_year
export delimited using "$regression_exports/twfe_002_mobile_post_interactions_sample_counts.csv", replace
export delimited using "$tables/twfe_002_mobile_post_interactions_sample_counts.csv", replace

use "`exclusions_dta'", clear
sort outcome window cutoff_year iso3
export delimited using "$regression_exports/twfe_002_mobile_post_interactions_excluded_countries.csv", replace

di as result "TWFE_002 complete. Review outputs in:"
di as result "  $regression_exports/twfe_002_mobile_post_interactions.csv"
di as result "  $tables/twfe_002_mobile_post_interactions.csv"
di as result "  $regression_exports/twfe_002_mobile_post_interactions_sample_counts.csv"
di as result "  $regression_exports/twfe_002_mobile_post_interactions_excluded_countries.csv"

log close

