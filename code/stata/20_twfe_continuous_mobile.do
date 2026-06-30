* Social media, smartphones, and mental health
* TWFE_001: continuous mobile exposure, primary outcomes
* Created: 2026-06-17
*
* Scope:
* - Primary outcomes: depression prevalence and anxiety prevalence.
* - Benchmark sample: all ages, both sexes.
* - Exposure: mobile cellular subscriptions per 100 people.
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

log using "$logs/20_twfe_continuous_mobile.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"

capture confirm file "`panel_dta'"
if _rc {
    di as error "Analysis panel Stata file not found: `panel_dta'"
    di as error "Run code/stata/03_import_analysis_panel.do first, or rebuild the analysis panel."
    exit 601
}

use "`panel_dta'", clear

* Keep only the TWFE_001 benchmark outcome sample.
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
    str40 spec_id ///
    str20 outcome ///
    str20 measure ///
    str20 age_group ///
    str12 sex ///
    str20 window ///
    int year_min ///
    int year_max ///
    int n_obs ///
    int n_countries ///
    double beta_mobile ///
    double se_mobile ///
    double p_mobile ///
    double ci95_low_mobile ///
    double ci95_high_mobile ///
    double beta_lngdp ///
    double se_lngdp ///
    double p_lngdp ///
    double r2 ///
    double r2_within ///
    double mean_outcome_pp ///
    double mean_mobile ///
    double sd_mobile ///
    using "`results_dta'", replace

postfile `samples' ///
    str40 spec_id ///
    str20 outcome ///
    str20 measure ///
    str20 age_group ///
    str12 sex ///
    str20 window ///
    int year_min ///
    int year_max ///
    int candidate_obs ///
    int candidate_countries ///
    int missing_outcome_obs ///
    int missing_mobile_obs ///
    int missing_gdp_obs ///
    int missing_mobile_or_gdp_obs ///
    int analysis_obs ///
    int analysis_countries ///
    using "`samples_dta'", replace

postfile `exclusions' ///
    str40 spec_id ///
    str20 outcome ///
    str20 window ///
    str3 iso3 ///
    str80 canonical_country ///
    str50 reason ///
    using "`exclusions_dta'", replace

local outcomes depression anxiety
local windows full_1990_2021 pre_covid_1990_2019 era_2000_2019 era_2005_2019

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

        local spec_id "TWFE_001_`outcome'_`window'"

        di as text "------------------------------------------------------------"
        di as text "Running `spec_id'"
        di as text "Outcome: `outcome'; years: `ymin'-`ymax'"

        preserve
            keep if cause_std == "`outcome'"
            keep if inrange(year, `ymin', `ymax')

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

            gen byte usable = !missing(outcome_pp, mobile_cell_subs_per100, ln_gdp_pc_ppp_2021, country_id, year)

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
                (`ymin') ///
                (`ymax') ///
                (`candidate_obs') ///
                (`candidate_countries') ///
                (`missing_outcome_obs') ///
                (`missing_mobile_obs') ///
                (`missing_gdp_obs') ///
                (`missing_mobile_or_gdp_obs') ///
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
                    (`ymin') ///
                    (`ymax') ///
                    (`analysis_obs') ///
                    (`analysis_countries') ///
                    (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.)
                restore
                continue
            }

            quietly summarize outcome_pp
            local mean_outcome_pp = r(mean)

            quietly summarize mobile_cell_subs_per100
            local mean_mobile = r(mean)
            local sd_mobile = r(sd)

            reghdfe outcome_pp mobile_cell_subs_per100 ln_gdp_pc_ppp_2021, ///
                absorb(country_id year) vce(cluster country_id)

            local beta_mobile = _b[mobile_cell_subs_per100]
            local se_mobile = _se[mobile_cell_subs_per100]
            local p_mobile = 2 * ttail(e(df_r), abs(`beta_mobile' / `se_mobile'))
            local ci95_low_mobile = `beta_mobile' - invttail(e(df_r), 0.025) * `se_mobile'
            local ci95_high_mobile = `beta_mobile' + invttail(e(df_r), 0.025) * `se_mobile'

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
                (`analysis_obs') ///
                (`analysis_countries') ///
                (`beta_mobile') ///
                (`se_mobile') ///
                (`p_mobile') ///
                (`ci95_low_mobile') ///
                (`ci95_high_mobile') ///
                (`beta_lngdp') ///
                (`se_lngdp') ///
                (`p_lngdp') ///
                (`r2') ///
                (`r2_within') ///
                (`mean_outcome_pp') ///
                (`mean_mobile') ///
                (`sd_mobile')
        restore
    }
}

postclose `results'
postclose `samples'
postclose `exclusions'

di as text "------------------------------------------------------------"
di as text "Writing TWFE_001 exports"

use "`results_dta'", clear
order spec_id outcome measure age_group sex window year_min year_max n_obs n_countries ///
    beta_mobile se_mobile p_mobile ci95_low_mobile ci95_high_mobile ///
    beta_lngdp se_lngdp p_lngdp r2 r2_within mean_outcome_pp mean_mobile sd_mobile
sort outcome window
export delimited using "$regression_exports/twfe_001_continuous_mobile_primary.csv", replace
export delimited using "$tables/twfe_001_continuous_mobile_primary.csv", replace
save "$regression_exports/twfe_001_continuous_mobile_primary.dta", replace

use "`samples_dta'", clear
order spec_id outcome measure age_group sex window year_min year_max candidate_obs candidate_countries ///
    missing_outcome_obs missing_mobile_obs missing_gdp_obs missing_mobile_or_gdp_obs analysis_obs analysis_countries
sort outcome window
export delimited using "$regression_exports/twfe_001_continuous_mobile_sample_counts.csv", replace
export delimited using "$tables/twfe_001_continuous_mobile_sample_counts.csv", replace

use "`exclusions_dta'", clear
sort outcome window iso3
export delimited using "$regression_exports/twfe_001_continuous_mobile_excluded_countries.csv", replace

di as result "TWFE_001 complete. Review outputs in:"
di as result "  $regression_exports/twfe_001_continuous_mobile_primary.csv"
di as result "  $tables/twfe_001_continuous_mobile_primary.csv"
di as result "  $regression_exports/twfe_001_continuous_mobile_sample_counts.csv"
di as result "  $regression_exports/twfe_001_continuous_mobile_excluded_countries.csv"

log close

