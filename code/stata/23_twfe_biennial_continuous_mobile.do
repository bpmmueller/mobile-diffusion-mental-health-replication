* Social media, smartphones, and mental health
* TWFE_004: biennial continuous mobile robustness
* Created: 2026-06-17
*
* Scope:
* - Primary outcomes: depression prevalence and anxiety prevalence.
* - Heterogeneity: all available age groups and sex groups.
* - Windows: non-overlapping two-year periods for 2000-2019, 2005-2018, and 2006-2019.
* - Exposure: two-year average mobile cellular subscriptions per 100 people.
* - Control: two-year average log GDP per capita PPP, constant 2021 international dollars.
* - Fixed effects: country/entity and two-year period.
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

log using "$logs/23_twfe_biennial_continuous_mobile.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"

capture confirm file "`panel_dta'"
if _rc {
    di as error "Analysis panel Stata file not found: `panel_dta'"
    di as error "Run code/stata/03_import_analysis_panel.do first, or rebuild the analysis panel."
    exit 601
}

use "`panel_dta'", clear

* Keep only the TWFE_004 primary outcome sample.
keep if inlist(cause_std, "depression", "anxiety")
keep if measure_std == "prevalence"
keep if metric_std == "percent"

gen double outcome_pp = val * 100
label var outcome_pp "GBD outcome, percentage points"

compress

tempfile annual_base
save "`annual_base'", replace

tempname results samples exclusions
tempfile results_dta samples_dta exclusions_dta

postfile `results' ///
    str90 spec_id ///
    str20 outcome ///
    str20 measure ///
    str20 age_group ///
    double age_start ///
    double age_end ///
    str12 sex ///
    str24 window ///
    int year_min ///
    int year_max ///
    int period_base ///
    int n_periods ///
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
    str90 spec_id ///
    str20 outcome ///
    str20 measure ///
    str20 age_group ///
    double age_start ///
    double age_end ///
    str12 sex ///
    str24 window ///
    int year_min ///
    int year_max ///
    int period_base ///
    int candidate_obs ///
    int candidate_countries ///
    int incomplete_outcome_pair_obs ///
    int incomplete_mobile_pair_obs ///
    int incomplete_gdp_pair_obs ///
    int incomplete_mob_or_gdp_pair_obs ///
    int analysis_obs ///
    int analysis_countries ///
    int n_periods ///
    using "`samples_dta'", replace

postfile `exclusions' ///
    str90 spec_id ///
    str20 outcome ///
    str20 age_group ///
    str12 sex ///
    str24 window ///
    str3 iso3 ///
    str80 canonical_country ///
    str50 reason ///
    using "`exclusions_dta'", replace

local outcomes depression anxiety
local sexes both female male
local windows biennial_2000_2019 biennial_2005_2018 biennial_2006_2019

foreach outcome of local outcomes {

    use "`annual_base'", clear
    quietly levelsof age_std if cause_std == "`outcome'", local(age_groups)

    foreach age_group of local age_groups {
        foreach sex of local sexes {
            foreach window of local windows {

                if "`window'" == "biennial_2000_2019" {
                    local ymin = 2000
                    local ymax = 2019
                    local pbase = 2000
                }
                else if "`window'" == "biennial_2005_2018" {
                    local ymin = 2005
                    local ymax = 2018
                    local pbase = 2005
                }
                else if "`window'" == "biennial_2006_2019" {
                    local ymin = 2006
                    local ymax = 2019
                    local pbase = 2006
                }
                else {
                    di as error "Unknown window: `window'"
                    exit 198
                }

                local spec_id "TWFE_004_`outcome'_`age_group'_`sex'_`window'"

                di as text "------------------------------------------------------------"
                di as text "Running `spec_id'"
                di as text "Outcome: `outcome'; age: `age_group'; sex: `sex'; window: `window'"

                use "`annual_base'", clear
                keep if cause_std == "`outcome'"
                keep if age_std == "`age_group'"
                keep if sex_std == "`sex'"
                keep if inrange(year, `ymin', `ymax')

                gen int period_start = `pbase' + 2 * floor((year - `pbase') / 2)
                gen int period_end = period_start + 1
                keep if period_start >= `ymin' & period_end <= `ymax'

                collapse ///
                    (mean) outcome_pp mobile_cell_subs_per100 ln_gdp_pc_ppp_2021 age_start age_end ///
                    (count) n_outcome_years=outcome_pp ///
                            n_mobile_years=mobile_cell_subs_per100 ///
                            n_gdp_years=ln_gdp_pc_ppp_2021, ///
                    by(iso3 canonical_country cause_std measure_std metric_std age_std sex_std period_start period_end)

                gen byte complete_pair = n_outcome_years == 2 & n_mobile_years == 2 & n_gdp_years == 2

                encode iso3, gen(country_id)
                egen period_id = group(period_start)

                quietly summarize age_start
                local model_age_start = r(min)
                quietly summarize age_end
                local model_age_end = r(max)

                quietly count
                local candidate_obs = r(N)

                quietly levelsof iso3 if !missing(iso3), local(candidate_country_list)
                local candidate_countries : word count `candidate_country_list'

                quietly count if n_outcome_years < 2
                local incomplete_outcome_pair_obs = r(N)

                quietly count if n_mobile_years < 2
                local incomplete_mobile_pair_obs = r(N)

                quietly count if n_gdp_years < 2
                local incomplete_gdp_pair_obs = r(N)

                quietly count if n_mobile_years < 2 | n_gdp_years < 2
                local incomplete_mob_or_gdp_pair_obs = r(N)

                bysort iso3: egen byte any_usable_country = max(complete_pair)
                bysort iso3: egen max_mobile_years_country = max(n_mobile_years)
                bysort iso3: egen max_gdp_years_country = max(n_gdp_years)
                bysort iso3: gen byte first_country_row = _n == 1

                forvalues i = 1/`=_N' {
                    if first_country_row[`i'] == 1 & any_usable_country[`i'] == 0 {
                        local excl_iso = iso3[`i']
                        local excl_country = canonical_country[`i']
                        local excl_reason "no_complete_two_year_pairs"

                        if max_mobile_years_country[`i'] == 0 & max_gdp_years_country[`i'] == 0 {
                            local excl_reason "no_nonmissing_mobile_or_gdp"
                        }
                        else if max_mobile_years_country[`i'] == 0 {
                            local excl_reason "no_nonmissing_mobile"
                        }
                        else if max_gdp_years_country[`i'] == 0 {
                            local excl_reason "no_nonmissing_gdp"
                        }

                        post `exclusions' ///
                            ("`spec_id'") ///
                            ("`outcome'") ///
                            ("`age_group'") ///
                            ("`sex'") ///
                            ("`window'") ///
                            ("`excl_iso'") ///
                            ("`excl_country'") ///
                            ("`excl_reason'")
                    }
                }

                keep if complete_pair == 1

                quietly count
                local analysis_obs = r(N)

                quietly levelsof iso3 if !missing(iso3), local(analysis_country_list)
                local analysis_countries : word count `analysis_country_list'

                quietly levelsof period_start if !missing(period_start), local(analysis_period_list)
                local n_periods : word count `analysis_period_list'

                post `samples' ///
                    ("`spec_id'") ///
                    ("`outcome'") ///
                    ("prevalence") ///
                    ("`age_group'") ///
                    (`model_age_start') ///
                    (`model_age_end') ///
                    ("`sex'") ///
                    ("`window'") ///
                    (`ymin') ///
                    (`ymax') ///
                    (`pbase') ///
                    (`candidate_obs') ///
                    (`candidate_countries') ///
                    (`incomplete_outcome_pair_obs') ///
                    (`incomplete_mobile_pair_obs') ///
                    (`incomplete_gdp_pair_obs') ///
                    (`incomplete_mob_or_gdp_pair_obs') ///
                    (`analysis_obs') ///
                    (`analysis_countries') ///
                    (`n_periods')

                if `analysis_obs' == 0 | `analysis_countries' < 2 | `n_periods' < 2 {
                    di as error "Skipping `spec_id': insufficient observations, countries, or periods."
                    post `results' ///
                        ("`spec_id'") ///
                        ("`outcome'") ///
                        ("prevalence") ///
                        ("`age_group'") ///
                        (`model_age_start') ///
                        (`model_age_end') ///
                        ("`sex'") ///
                        ("`window'") ///
                        (`ymin') ///
                        (`ymax') ///
                        (`pbase') ///
                        (`n_periods') ///
                        (`analysis_obs') ///
                        (`analysis_countries') ///
                        (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.) (.)
                    continue
                }

                quietly summarize outcome_pp
                local mean_outcome_pp = r(mean)

                quietly summarize mobile_cell_subs_per100
                local mean_mobile = r(mean)
                local sd_mobile = r(sd)

                reghdfe outcome_pp mobile_cell_subs_per100 ln_gdp_pc_ppp_2021, ///
                    absorb(country_id period_id) vce(cluster country_id)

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
                    ("`age_group'") ///
                    (`model_age_start') ///
                    (`model_age_end') ///
                    ("`sex'") ///
                    ("`window'") ///
                    (`ymin') ///
                    (`ymax') ///
                    (`pbase') ///
                    (`n_periods') ///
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
            }
        }
    }
}

postclose `results'
postclose `samples'
postclose `exclusions'

di as text "------------------------------------------------------------"
di as text "Writing TWFE_004 exports"

use "`results_dta'", clear
gen double beta_mobile_per100 = beta_mobile * 100
gen double se_mobile_per100 = se_mobile * 100
gen double ci95_low_mobile_per100 = ci95_low_mobile * 100
gen double ci95_high_mobile_per100 = ci95_high_mobile * 100
gen byte significant_5pct = p_mobile < 0.05 if !missing(p_mobile)

order spec_id outcome measure age_group age_start age_end sex window year_min year_max period_base n_periods n_obs n_countries ///
    beta_mobile beta_mobile_per100 se_mobile se_mobile_per100 p_mobile ci95_low_mobile ci95_high_mobile ///
    ci95_low_mobile_per100 ci95_high_mobile_per100 ///
    beta_lngdp se_lngdp p_lngdp r2 r2_within mean_outcome_pp mean_mobile sd_mobile significant_5pct
sort outcome window sex age_start age_end age_group
export delimited using "$regression_exports/twfe_004_biennial_continuous_mobile.csv", replace
export delimited using "$tables/twfe_004_biennial_continuous_mobile.csv", replace
save "$regression_exports/twfe_004_biennial_continuous_mobile.dta", replace

preserve
    keep if age_group == "all_ages"
    sort outcome window sex
    export delimited using "$tables/twfe_004_biennial_continuous_mobile_all_ages.csv", replace
restore

keep spec_id outcome age_group age_start age_end sex window year_min year_max period_base n_periods n_obs n_countries ///
    beta_mobile_per100 se_mobile_per100 p_mobile ci95_low_mobile_per100 ci95_high_mobile_per100 ///
    mean_outcome_pp mean_mobile significant_5pct
sort outcome window sex age_start age_end age_group
export delimited using "$tables/twfe_004_biennial_mobile_plot_data.csv", replace

use "`samples_dta'", clear
order spec_id outcome measure age_group age_start age_end sex window year_min year_max period_base candidate_obs candidate_countries ///
    incomplete_outcome_pair_obs incomplete_mobile_pair_obs incomplete_gdp_pair_obs incomplete_mob_or_gdp_pair_obs ///
    analysis_obs analysis_countries n_periods
sort outcome window sex age_start age_end age_group
export delimited using "$regression_exports/twfe_004_biennial_continuous_mobile_sample_counts.csv", replace
export delimited using "$tables/twfe_004_biennial_continuous_mobile_sample_counts.csv", replace

use "`exclusions_dta'", clear
sort outcome window sex age_group iso3
export delimited using "$regression_exports/twfe_004_biennial_continuous_mobile_excluded_countries.csv", replace

di as result "TWFE_004 complete. Review outputs in:"
di as result "  $regression_exports/twfe_004_biennial_continuous_mobile.csv"
di as result "  $tables/twfe_004_biennial_continuous_mobile.csv"
di as result "  $tables/twfe_004_biennial_continuous_mobile_all_ages.csv"
di as result "  $tables/twfe_004_biennial_mobile_plot_data.csv"
di as result "  $regression_exports/twfe_004_biennial_continuous_mobile_sample_counts.csv"
di as result "  $regression_exports/twfe_004_biennial_continuous_mobile_excluded_countries.csv"

log close

