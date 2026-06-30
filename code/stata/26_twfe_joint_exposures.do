* Social media, smartphones, and mental health
* TWFE_007: diagnostic joint ICT exposure models
* Created: 2026-06-17
*
* Scope:
* - Primary outcomes: depression prevalence and anxiety prevalence.
* - Benchmark sample: all ages, both sexes.
* - Windows: 2000-2019 and 2005-2019.
* - Exposures: standardized mobile subscriptions, internet users, fixed broadband.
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

log using "$logs/26_twfe_joint_exposures.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"

capture confirm file "`panel_dta'"
if _rc {
    di as error "Analysis panel Stata file not found: `panel_dta'"
    di as error "Run code/stata/03_import_analysis_panel.do first, or rebuild the analysis panel."
    exit 601
}

use "`panel_dta'", clear

* Keep only the TWFE_007 primary benchmark outcome sample.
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

tempname coefs models samples exclusions
tempfile coefs_dta models_dta samples_dta exclusions_dta

postfile `coefs' ///
    str90 spec_id ///
    str20 outcome ///
    str20 measure ///
    str20 age_group ///
    str12 sex ///
    str20 window ///
    str20 exposure_key ///
    str40 exposure_var ///
    int year_min ///
    int year_max ///
    int n_obs ///
    int n_countries ///
    double beta_z ///
    double se_z ///
    double p_z ///
    double ci95_low_z ///
    double ci95_high_z ///
    double mean_outcome_pp ///
    double mean_exposure ///
    double sd_exposure ///
    byte significant_5pct ///
    using "`coefs_dta'", replace

postfile `models' ///
    str90 spec_id ///
    str20 outcome ///
    str20 measure ///
    str20 age_group ///
    str12 sex ///
    str20 window ///
    int year_min ///
    int year_max ///
    int n_obs ///
    int n_countries ///
    double beta_z_mobile ///
    double se_z_mobile ///
    double p_z_mobile ///
    double ci95_low_z_mobile ///
    double ci95_high_z_mobile ///
    double beta_z_internet ///
    double se_z_internet ///
    double p_z_internet ///
    double ci95_low_z_internet ///
    double ci95_high_z_internet ///
    double beta_z_broadband ///
    double se_z_broadband ///
    double p_z_broadband ///
    double ci95_low_z_broadband ///
    double ci95_high_z_broadband ///
    double beta_lngdp ///
    double se_lngdp ///
    double p_lngdp ///
    double r2 ///
    double r2_within ///
    double mean_outcome_pp ///
    double mean_mobile ///
    double sd_mobile ///
    double mean_internet ///
    double sd_internet ///
    double mean_broadband ///
    double sd_broadband ///
    double raw_corr_mobile_internet ///
    double raw_corr_mobile_broadband ///
    double raw_corr_internet_broadband ///
    double resid_corr_mobile_internet ///
    double resid_corr_mobile_broadband ///
    double resid_corr_internet_broadband ///
    using "`models_dta'", replace

postfile `samples' ///
    str90 spec_id ///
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
    int missing_internet_obs ///
    int missing_broadband_obs ///
    int missing_any_exposure_obs ///
    int missing_gdp_obs ///
    int missing_any_exp_gdp_obs ///
    int analysis_obs ///
    int analysis_countries ///
    using "`samples_dta'", replace

postfile `exclusions' ///
    str90 spec_id ///
    str20 outcome ///
    str20 window ///
    str3 iso3 ///
    str80 canonical_country ///
    str60 reason ///
    using "`exclusions_dta'", replace

local outcomes depression anxiety
local windows era_2000_2019 era_2005_2019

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

        local spec_id "TWFE_007_`outcome'_`window'"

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

            quietly count if missing(internet_users_pct)
            local missing_internet_obs = r(N)

            quietly count if missing(fixed_broadband_subs_per100)
            local missing_broadband_obs = r(N)

            quietly count if missing(mobile_cell_subs_per100) | missing(internet_users_pct) | missing(fixed_broadband_subs_per100)
            local missing_any_exposure_obs = r(N)

            quietly count if missing(ln_gdp_pc_ppp_2021)
            local missing_gdp_obs = r(N)

            quietly count if missing(mobile_cell_subs_per100) | missing(internet_users_pct) | missing(fixed_broadband_subs_per100) | missing(ln_gdp_pc_ppp_2021)
            local missing_any_exp_gdp_obs = r(N)

            gen byte usable = !missing(outcome_pp, mobile_cell_subs_per100, internet_users_pct, ///
                fixed_broadband_subs_per100, ln_gdp_pc_ppp_2021, country_id, year)

            bysort iso3: egen byte any_usable_country = max(usable)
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

                    if nonmiss_mobile_country[`i'] == 0 | nonmiss_internet_country[`i'] == 0 | nonmiss_broadband_country[`i'] == 0 {
                        local excl_reason "no_nonmissing_common_exposure"
                    }
                    if nonmiss_gdp_country[`i'] == 0 {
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
                (`missing_internet_obs') ///
                (`missing_broadband_obs') ///
                (`missing_any_exposure_obs') ///
                (`missing_gdp_obs') ///
                (`missing_any_exp_gdp_obs') ///
                (`analysis_obs') ///
                (`analysis_countries')

            if `analysis_obs' == 0 | `analysis_countries' < 2 {
                di as error "Skipping `spec_id': insufficient observations or countries."
                post `models' ///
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
                    (.) (.) (.) (.) (.) ///
                    (.) (.) (.) (.) (.) ///
                    (.) (.) (.) (.) (.) ///
                    (.) (.) (.) (.) (.) ///
                    (.) (.) (.) (.) (.) (.) (.) ///
                    (.) (.) (.) (.) (.) (.)
                restore
                continue
            }

            quietly summarize outcome_pp
            local mean_outcome_pp = r(mean)

            quietly summarize mobile_cell_subs_per100
            local mean_mobile = r(mean)
            local sd_mobile = r(sd)

            quietly summarize internet_users_pct
            local mean_internet = r(mean)
            local sd_internet = r(sd)

            quietly summarize fixed_broadband_subs_per100
            local mean_broadband = r(mean)
            local sd_broadband = r(sd)

            if `sd_mobile' == 0 | `sd_internet' == 0 | `sd_broadband' == 0 {
                di as error "Skipping `spec_id': one or more exposures have zero variance."
                restore
                continue
            }

            gen double z_mobile = (mobile_cell_subs_per100 - `mean_mobile') / `sd_mobile'
            gen double z_internet = (internet_users_pct - `mean_internet') / `sd_internet'
            gen double z_broadband = (fixed_broadband_subs_per100 - `mean_broadband') / `sd_broadband'

            quietly correlate mobile_cell_subs_per100 internet_users_pct fixed_broadband_subs_per100
            matrix RawCorr = r(C)
            local raw_corr_mobile_internet = RawCorr[1,2]
            local raw_corr_mobile_broadband = RawCorr[1,3]
            local raw_corr_internet_broadband = RawCorr[2,3]

            quietly regress z_mobile ln_gdp_pc_ppp_2021 i.country_id i.year
            predict double rz_mobile, resid
            quietly regress z_internet ln_gdp_pc_ppp_2021 i.country_id i.year
            predict double rz_internet, resid
            quietly regress z_broadband ln_gdp_pc_ppp_2021 i.country_id i.year
            predict double rz_broadband, resid

            quietly correlate rz_mobile rz_internet rz_broadband
            matrix ResCorr = r(C)
            local resid_corr_mobile_internet = ResCorr[1,2]
            local resid_corr_mobile_broadband = ResCorr[1,3]
            local resid_corr_internet_broadband = ResCorr[2,3]

            capture noisily reghdfe outcome_pp z_mobile z_internet z_broadband ln_gdp_pc_ppp_2021, ///
                absorb(country_id year) vce(cluster country_id)

            if _rc {
                di as error "Regression failed for `spec_id'; posting missing model results."
                post `models' ///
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
                    (.) (.) (.) (.) (.) ///
                    (.) (.) (.) (.) (.) ///
                    (.) (.) (.) (.) (.) ///
                    (.) (.) (.) (.) (.) ///
                    (`mean_outcome_pp') ///
                    (`mean_mobile') (`sd_mobile') ///
                    (`mean_internet') (`sd_internet') ///
                    (`mean_broadband') (`sd_broadband') ///
                    (`raw_corr_mobile_internet') ///
                    (`raw_corr_mobile_broadband') ///
                    (`raw_corr_internet_broadband') ///
                    (`resid_corr_mobile_internet') ///
                    (`resid_corr_mobile_broadband') ///
                    (`resid_corr_internet_broadband')
                restore
                continue
            }

            local n_obs = e(N)
            local r2 = e(r2)
            local r2_within = e(r2_within)

            local beta_z_mobile = _b[z_mobile]
            local se_z_mobile = _se[z_mobile]
            local p_z_mobile = 2 * ttail(e(df_r), abs(`beta_z_mobile' / `se_z_mobile'))
            local ci95_low_z_mobile = `beta_z_mobile' - invttail(e(df_r), 0.025) * `se_z_mobile'
            local ci95_high_z_mobile = `beta_z_mobile' + invttail(e(df_r), 0.025) * `se_z_mobile'

            local beta_z_internet = _b[z_internet]
            local se_z_internet = _se[z_internet]
            local p_z_internet = 2 * ttail(e(df_r), abs(`beta_z_internet' / `se_z_internet'))
            local ci95_low_z_internet = `beta_z_internet' - invttail(e(df_r), 0.025) * `se_z_internet'
            local ci95_high_z_internet = `beta_z_internet' + invttail(e(df_r), 0.025) * `se_z_internet'

            local beta_z_broadband = _b[z_broadband]
            local se_z_broadband = _se[z_broadband]
            local p_z_broadband = 2 * ttail(e(df_r), abs(`beta_z_broadband' / `se_z_broadband'))
            local ci95_low_z_broadband = `beta_z_broadband' - invttail(e(df_r), 0.025) * `se_z_broadband'
            local ci95_high_z_broadband = `beta_z_broadband' + invttail(e(df_r), 0.025) * `se_z_broadband'

            local beta_lngdp = _b[ln_gdp_pc_ppp_2021]
            local se_lngdp = _se[ln_gdp_pc_ppp_2021]
            local p_lngdp = 2 * ttail(e(df_r), abs(`beta_lngdp' / `se_lngdp'))

            post `models' ///
                ("`spec_id'") ///
                ("`outcome'") ///
                ("prevalence") ///
                ("all_ages") ///
                ("both") ///
                ("`window'") ///
                (`ymin') ///
                (`ymax') ///
                (`n_obs') ///
                (`analysis_countries') ///
                (`beta_z_mobile') ///
                (`se_z_mobile') ///
                (`p_z_mobile') ///
                (`ci95_low_z_mobile') ///
                (`ci95_high_z_mobile') ///
                (`beta_z_internet') ///
                (`se_z_internet') ///
                (`p_z_internet') ///
                (`ci95_low_z_internet') ///
                (`ci95_high_z_internet') ///
                (`beta_z_broadband') ///
                (`se_z_broadband') ///
                (`p_z_broadband') ///
                (`ci95_low_z_broadband') ///
                (`ci95_high_z_broadband') ///
                (`beta_lngdp') ///
                (`se_lngdp') ///
                (`p_lngdp') ///
                (`r2') ///
                (`r2_within') ///
                (`mean_outcome_pp') ///
                (`mean_mobile') ///
                (`sd_mobile') ///
                (`mean_internet') ///
                (`sd_internet') ///
                (`mean_broadband') ///
                (`sd_broadband') ///
                (`raw_corr_mobile_internet') ///
                (`raw_corr_mobile_broadband') ///
                (`raw_corr_internet_broadband') ///
                (`resid_corr_mobile_internet') ///
                (`resid_corr_mobile_broadband') ///
                (`resid_corr_internet_broadband')

            local sig_mobile = (`p_z_mobile' < 0.05)
            local sig_internet = (`p_z_internet' < 0.05)
            local sig_broadband = (`p_z_broadband' < 0.05)

            post `coefs' ///
                ("`spec_id'") ///
                ("`outcome'") ///
                ("prevalence") ///
                ("all_ages") ///
                ("both") ///
                ("`window'") ///
                ("mobile") ///
                ("mobile_cell_subs_per100") ///
                (`ymin') ///
                (`ymax') ///
                (`n_obs') ///
                (`analysis_countries') ///
                (`beta_z_mobile') ///
                (`se_z_mobile') ///
                (`p_z_mobile') ///
                (`ci95_low_z_mobile') ///
                (`ci95_high_z_mobile') ///
                (`mean_outcome_pp') ///
                (`mean_mobile') ///
                (`sd_mobile') ///
                (`sig_mobile')

            post `coefs' ///
                ("`spec_id'") ///
                ("`outcome'") ///
                ("prevalence") ///
                ("all_ages") ///
                ("both") ///
                ("`window'") ///
                ("internet") ///
                ("internet_users_pct") ///
                (`ymin') ///
                (`ymax') ///
                (`n_obs') ///
                (`analysis_countries') ///
                (`beta_z_internet') ///
                (`se_z_internet') ///
                (`p_z_internet') ///
                (`ci95_low_z_internet') ///
                (`ci95_high_z_internet') ///
                (`mean_outcome_pp') ///
                (`mean_internet') ///
                (`sd_internet') ///
                (`sig_internet')

            post `coefs' ///
                ("`spec_id'") ///
                ("`outcome'") ///
                ("prevalence") ///
                ("all_ages") ///
                ("both") ///
                ("`window'") ///
                ("broadband") ///
                ("fixed_broadband_subs_per100") ///
                (`ymin') ///
                (`ymax') ///
                (`n_obs') ///
                (`analysis_countries') ///
                (`beta_z_broadband') ///
                (`se_z_broadband') ///
                (`p_z_broadband') ///
                (`ci95_low_z_broadband') ///
                (`ci95_high_z_broadband') ///
                (`mean_outcome_pp') ///
                (`mean_broadband') ///
                (`sd_broadband') ///
                (`sig_broadband')
        restore
    }
}

postclose `coefs'
postclose `models'
postclose `samples'
postclose `exclusions'

di as text "------------------------------------------------------------"
di as text "Writing TWFE_007 exports"

use "`coefs_dta'", clear
order spec_id outcome measure age_group sex window exposure_key exposure_var ///
    year_min year_max n_obs n_countries beta_z se_z p_z ci95_low_z ci95_high_z ///
    mean_outcome_pp mean_exposure sd_exposure significant_5pct
sort outcome window exposure_key
export delimited using "$regression_exports/twfe_007_joint_exposures_coefficients.csv", replace
export delimited using "$tables/twfe_007_joint_exposures_coefficients.csv", replace
save "$regression_exports/twfe_007_joint_exposures_coefficients.dta", replace

use "`models_dta'", clear
order spec_id outcome measure age_group sex window year_min year_max n_obs n_countries ///
    beta_z_mobile se_z_mobile p_z_mobile ci95_low_z_mobile ci95_high_z_mobile ///
    beta_z_internet se_z_internet p_z_internet ci95_low_z_internet ci95_high_z_internet ///
    beta_z_broadband se_z_broadband p_z_broadband ci95_low_z_broadband ci95_high_z_broadband ///
    beta_lngdp se_lngdp p_lngdp r2 r2_within mean_outcome_pp ///
    mean_mobile sd_mobile mean_internet sd_internet mean_broadband sd_broadband ///
    raw_corr_mobile_internet raw_corr_mobile_broadband raw_corr_internet_broadband ///
    resid_corr_mobile_internet resid_corr_mobile_broadband resid_corr_internet_broadband
sort outcome window
export delimited using "$regression_exports/twfe_007_joint_exposures_models.csv", replace
export delimited using "$tables/twfe_007_joint_exposures_models.csv", replace
save "$regression_exports/twfe_007_joint_exposures_models.dta", replace

use "`samples_dta'", clear
order spec_id outcome measure age_group sex window year_min year_max candidate_obs candidate_countries ///
    missing_outcome_obs missing_mobile_obs missing_internet_obs missing_broadband_obs ///
    missing_any_exposure_obs missing_gdp_obs missing_any_exp_gdp_obs ///
    analysis_obs analysis_countries
sort outcome window
export delimited using "$regression_exports/twfe_007_joint_exposures_sample_counts.csv", replace
export delimited using "$tables/twfe_007_joint_exposures_sample_counts.csv", replace

use "`exclusions_dta'", clear
sort outcome window iso3
export delimited using "$regression_exports/twfe_007_joint_exposures_excluded_countries.csv", replace

di as result "TWFE_007 complete. Review outputs in:"
di as result "  $regression_exports/twfe_007_joint_exposures_coefficients.csv"
di as result "  $tables/twfe_007_joint_exposures_coefficients.csv"
di as result "  $regression_exports/twfe_007_joint_exposures_models.csv"
di as result "  $tables/twfe_007_joint_exposures_models.csv"
di as result "  $regression_exports/twfe_007_joint_exposures_sample_counts.csv"
di as result "  $regression_exports/twfe_007_joint_exposures_excluded_countries.csv"

log close

