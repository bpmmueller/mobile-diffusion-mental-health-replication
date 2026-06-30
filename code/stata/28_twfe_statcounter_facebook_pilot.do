* Social media, smartphones, and mental health
* TWFE_009: StatCounter Facebook-centered social-media ecology pilot
* Created: 2026-06-21
*
* Scope:
* - Outcomes: depression and anxiety prevalence.
* - Cells: all ages plus ages 20-24, 25-29, 30-34, and 35-39;
*   both sexes, female, and male.
* - Windows: 2009-2019 and 2010-2019.
* - Main StatCounter exposure: Facebook share of social-media referrals.
* - Saturated exposure: country-specific Facebook peak-to-date share.
* - Interaction: mobile subscriptions x Facebook peak-to-date share fraction.
* - Controls: log GDP per capita PPP; mobile included in the interaction model
*   and in a robustness model with Facebook peak-to-date share.
* - Fixed effects: country/entity and year.
* - Standard errors: clustered by country/entity.
*
* Interpretation:
* StatCounter variables measure platform composition of social-media referral
* traffic, not total social-media use. The cumulative Facebook measure should be
* interpreted as a proxy for a Facebook-centered, feed-based social-media ecology.
*
* This script writes code outputs for the user to run locally in Stata.
* It does not interpret results.

version 17
clear all
set more off
set linesize 255
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/28_twfe_statcounter_facebook_pilot.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"
local sc_year_dta "$data_analysis/analysis_country_year_statcounter.dta"

capture confirm file "`panel_dta'"
if _rc {
    di as error "Analysis panel Stata file not found: `panel_dta'"
    di as error "Run code/stata/03_import_analysis_panel.do first, or rebuild the analysis panel."
    exit 601
}

capture confirm file "`sc_year_dta'"
if _rc {
    di as error "StatCounter annual sidecar not found: `sc_year_dta'"
    di as error "Run code/python/09_merge_statcounter_analysis_panel.py first."
    exit 601
}

*******************************************************
* 1. Prepare StatCounter annual exposure sidecar
*******************************************************

use "`sc_year_dta'", clear

keep iso3 year sc_facebook sc_youtube sc_twitter sc_instagram sc_pinterest ///
    sc_reddit sc_top_platform sc_top_share sc_hhi sc_n_platforms sc_share_sum ///
    sc_year_in_source sc_country_in_source sc_core_present sc_fb_ge50 sc_fb_ge75 ///
    sc_fb_ge90 sc_facebook_centered sc_facebook_relevant sc_merge_status

keep if inrange(year, 2009, 2019)
sort iso3 year

gen double sc_fb_raw = sc_facebook
label var sc_fb_raw "StatCounter Facebook share, annual percent"

gen double sc_fb_peak_to_date = sc_fb_raw if sc_core_present == 1
bysort iso3 (year): replace sc_fb_peak_to_date = max(sc_fb_peak_to_date, sc_fb_peak_to_date[_n-1]) if _n > 1
label var sc_fb_peak_to_date "Facebook share peak-to-date, annual percent"

gen double sc_fb_peak_frac = sc_fb_peak_to_date / 100
label var sc_fb_peak_frac "Facebook peak-to-date share fraction"

bysort iso3: egen double sc_fb_peak_2009_2019 = max(sc_fb_raw)
bysort iso3: egen int sc_fb_peak_year = min(cond(sc_fb_raw == sc_fb_peak_2009_2019 & sc_core_present == 1, year, .))
gen byte sc_fb_after_peak = year > sc_fb_peak_year if !missing(sc_fb_peak_year)
label var sc_fb_peak_2009_2019 "Maximum Facebook share in 2009-2019"
label var sc_fb_peak_year "Year of maximum Facebook share in 2009-2019"
label var sc_fb_after_peak "Observation after country-specific Facebook-share peak"

tempfile sc_exposure
save "`sc_exposure'", replace

preserve
    keep if sc_core_present == 1
    collapse ///
        (count) n_country_years = sc_fb_raw ///
        (mean) mean_fb_raw = sc_fb_raw ///
               mean_fb_peak_to_date = sc_fb_peak_to_date ///
               mean_top_share = sc_top_share ///
               mean_hhi = sc_hhi ///
        (p50) p50_fb_raw = sc_fb_raw ///
              p50_fb_peak_to_date = sc_fb_peak_to_date, ///
        by(year)

    sort year
    export delimited using "$regression_exports/twfe_009_statcounter_exposure_summary.csv", replace
    export delimited using "$tables/twfe_009_statcounter_exposure_summary.csv", replace
restore

*******************************************************
* 2. Prepare annual outcome panel with StatCounter merge
*******************************************************

use "`panel_dta'", clear

keep if inlist(cause_std, "depression", "anxiety")
keep if measure_std == "prevalence"
keep if metric_std == "percent"
keep if inrange(year, 2009, 2019)
keep if inlist(age_std, "all_ages", "20_24", "25_29", "30_34", "35_39")
keep if inlist(sex_std, "both", "female", "male")
drop if missing(iso3) | missing(year)

merge m:1 iso3 year using "`sc_exposure'", keep(master match) nogen

gen double outcome_pp = val * 100
label var outcome_pp "GBD outcome, percentage points"

encode iso3, gen(country_id)
label var country_id "Country/entity numeric id from ISO3"

gen double mobile_x_fb_peak = mobile_cell_subs_per100 * sc_fb_peak_frac
label var mobile_x_fb_peak "Mobile subscriptions x Facebook peak-to-date fraction"

gen byte sc_missing_or_absent = sc_core_present != 1
label var sc_missing_or_absent "StatCounter core variables absent or missing"

compress

tempfile twfe_base
save "`twfe_base'", replace

*******************************************************
* 3. Initialize result files
*******************************************************

tempname results samples
tempfile results_dta samples_dta

postfile `results' ///
    str110 spec_id ///
    str20 outcome ///
    str20 measure ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str12 sex ///
    str20 window ///
    str28 model_key ///
    str40 focal_var ///
    str80 model_label ///
    int year_min ///
    int year_max ///
    int n_obs ///
    int n_countries ///
    double b_fb ///
    double se_fb ///
    double p_fb ///
    double lo_fb ///
    double hi_fb ///
    double b_fb10 ///
    double se_fb10 ///
    double lo_fb10 ///
    double hi_fb10 ///
    double b_mobile ///
    double se_mobile ///
    double p_mobile ///
    double b_int ///
    double se_int ///
    double p_int ///
    double lo_int ///
    double hi_int ///
    double b_int10 ///
    double se_int10 ///
    double b_lngdp ///
    double se_lngdp ///
    double p_lngdp ///
    double r2 ///
    double r2_within ///
    double mean_outcome ///
    double mean_fb_raw ///
    double mean_fb_peak ///
    double mean_mobile ///
    double mean_int ///
    using "`results_dta'", replace

postfile `samples' ///
    str110 spec_id ///
    str20 outcome ///
    str24 age_group ///
    double age_start ///
    double age_end ///
    str12 sex ///
    str20 window ///
    str28 model_key ///
    int year_min ///
    int year_max ///
    int candidate_obs ///
    int candidate_countries ///
    int missing_outcome_obs ///
    int missing_sc_obs ///
    int missing_fb_peak_obs ///
    int missing_mobile_obs ///
    int missing_gdp_obs ///
    int missing_model_obs ///
    int analysis_obs ///
    int analysis_countries ///
    using "`samples_dta'", replace

*******************************************************
* 4. Run TWFE pilot
*******************************************************

local outcomes depression anxiety
local age_levels all_ages 20_24 25_29 30_34 35_39
local sex_levels both female male
local windows sc_2009_2019 sc_2010_2019
local models raw_fb peak_fb peak_fb_mobile mobile_x_peak_fb

foreach outcome of local outcomes {
    foreach age of local age_levels {
        foreach sex of local sex_levels {
            foreach window of local windows {

                if "`window'" == "sc_2009_2019" {
                    local ymin = 2009
                    local ymax = 2019
                }
                else if "`window'" == "sc_2010_2019" {
                    local ymin = 2010
                    local ymax = 2019
                }
                else {
                    di as error "Unknown window: `window'"
                    exit 198
                }

                foreach model of local models {

                    local rhs ""
                    local focal_var ""
                    local model_label ""
                    local fb_coef_var ""
                    local int_coef_var ""

                    if "`model'" == "raw_fb" {
                        local rhs "sc_fb_raw ln_gdp_pc_ppp_2021"
                        local focal_var "sc_fb_raw"
                        local fb_coef_var "sc_fb_raw"
                        local model_label "Raw annual Facebook share only"
                    }
                    else if "`model'" == "peak_fb" {
                        local rhs "sc_fb_peak_to_date ln_gdp_pc_ppp_2021"
                        local focal_var "sc_fb_peak_to_date"
                        local fb_coef_var "sc_fb_peak_to_date"
                        local model_label "Facebook share peak-to-date only"
                    }
                    else if "`model'" == "peak_fb_mobile" {
                        local rhs "sc_fb_peak_to_date mobile_cell_subs_per100 ln_gdp_pc_ppp_2021"
                        local focal_var "sc_fb_peak_to_date"
                        local fb_coef_var "sc_fb_peak_to_date"
                        local model_label "Facebook peak-to-date with mobile control"
                    }
                    else if "`model'" == "mobile_x_peak_fb" {
                        local rhs "sc_fb_peak_to_date mobile_cell_subs_per100 mobile_x_fb_peak ln_gdp_pc_ppp_2021"
                        local focal_var "mobile_x_fb_peak"
                        local fb_coef_var "sc_fb_peak_to_date"
                        local int_coef_var "mobile_x_fb_peak"
                        local model_label "Mobile interacted with Facebook peak-to-date"
                    }
                    else {
                        di as error "Unknown model: `model'"
                        exit 198
                    }

                    local spec_id "TWFE_009_`outcome'_`age'_`sex'_`model'_`window'"

                    di as text "------------------------------------------------------------"
                    di as text "Running `spec_id'"

                    preserve
                        use "`twfe_base'", clear
                        keep if cause_std == "`outcome'"
                        keep if age_std == "`age'"
                        keep if sex_std == "`sex'"
                        keep if inrange(year, `ymin', `ymax')

                        quietly count
                        local candidate_obs = r(N)

                        quietly levelsof iso3 if !missing(iso3), local(candidate_country_list)
                        local candidate_countries : word count `candidate_country_list'

                        quietly summarize age_start, meanonly
                        local age_start_val = r(min)
                        quietly summarize age_end, meanonly
                        local age_end_val = r(max)

                        quietly count if missing(outcome_pp)
                        local missing_outcome_obs = r(N)

                        quietly count if sc_core_present != 1 | missing(sc_fb_raw)
                        local missing_sc_obs = r(N)

                        quietly count if missing(sc_fb_peak_to_date)
                        local missing_fb_peak_obs = r(N)

                        quietly count if missing(mobile_cell_subs_per100)
                        local missing_mobile_obs = r(N)

                        quietly count if missing(ln_gdp_pc_ppp_2021)
                        local missing_gdp_obs = r(N)

                        gen byte usable = !missing(outcome_pp, country_id, year) & sc_core_present == 1
                        foreach rhs_var of local rhs {
                            replace usable = 0 if missing(`rhs_var')
                        }

                        quietly count if usable == 0
                        local missing_model_obs = r(N)

                        quietly count if usable == 1
                        local analysis_obs = r(N)

                        egen byte sample_country_tag = tag(country_id) if usable == 1
                        quietly count if sample_country_tag == 1
                        local analysis_countries = r(N)

                        local b_fb = .
                        local se_fb = .
                        local p_fb = .
                        local lo_fb = .
                        local hi_fb = .
                        local b_fb10 = .
                        local se_fb10 = .
                        local lo_fb10 = .
                        local hi_fb10 = .

                        local b_mobile = .
                        local se_mobile = .
                        local p_mobile = .

                        local b_int = .
                        local se_int = .
                        local p_int = .
                        local lo_int = .
                        local hi_int = .
                        local b_int10 = .
                        local se_int10 = .

                        local b_lngdp = .
                        local se_lngdp = .
                        local p_lngdp = .
                        local r2 = .
                        local r2_within = .
                        local mean_outcome = .
                        local mean_fb_raw = .
                        local mean_fb_peak = .
                        local mean_mobile = .
                        local mean_int = .

                        if `analysis_obs' > 0 & `analysis_countries' > 1 {
                            capture noisily reghdfe outcome_pp `rhs' if usable == 1, ///
                                absorb(country_id year) vce(cluster country_id)

                            if _rc == 0 {
                                local df_r = e(df_r)
                                local crit = invttail(`df_r', 0.025)

                                local r2 = e(r2)
                                capture local r2_within = e(r2_within)

                                quietly summarize outcome_pp if e(sample), meanonly
                                local mean_outcome = r(mean)
                                quietly summarize sc_fb_raw if e(sample), meanonly
                                local mean_fb_raw = r(mean)
                                quietly summarize sc_fb_peak_to_date if e(sample), meanonly
                                local mean_fb_peak = r(mean)
                                quietly summarize mobile_cell_subs_per100 if e(sample), meanonly
                                local mean_mobile = r(mean)
                                quietly summarize mobile_x_fb_peak if e(sample), meanonly
                                local mean_int = r(mean)

                                if "`fb_coef_var'" != "" {
                                    capture scalar __b_fb = _b[`fb_coef_var']
                                    if _rc == 0 {
                                        scalar __se_fb = _se[`fb_coef_var']
                                        local b_fb = scalar(__b_fb)
                                        local se_fb = scalar(__se_fb)
                                        local p_fb = 2 * ttail(`df_r', abs(`b_fb' / `se_fb'))
                                        local lo_fb = `b_fb' - `crit' * `se_fb'
                                        local hi_fb = `b_fb' + `crit' * `se_fb'
                                        local b_fb10 = 10 * `b_fb'
                                        local se_fb10 = 10 * `se_fb'
                                        local lo_fb10 = 10 * `lo_fb'
                                        local hi_fb10 = 10 * `hi_fb'
                                    }
                                }

                                capture scalar __b_m = _b[mobile_cell_subs_per100]
                                if _rc == 0 {
                                    scalar __se_m = _se[mobile_cell_subs_per100]
                                    local b_mobile = scalar(__b_m)
                                    local se_mobile = scalar(__se_m)
                                    local p_mobile = 2 * ttail(`df_r', abs(`b_mobile' / `se_mobile'))
                                }

                                if "`int_coef_var'" != "" {
                                    capture scalar __b_i = _b[`int_coef_var']
                                    if _rc == 0 {
                                        scalar __se_i = _se[`int_coef_var']
                                        local b_int = scalar(__b_i)
                                        local se_int = scalar(__se_i)
                                        local p_int = 2 * ttail(`df_r', abs(`b_int' / `se_int'))
                                        local lo_int = `b_int' - `crit' * `se_int'
                                        local hi_int = `b_int' + `crit' * `se_int'
                                        local b_int10 = 10 * `b_int'
                                        local se_int10 = 10 * `se_int'
                                    }
                                }

                                capture scalar __b_g = _b[ln_gdp_pc_ppp_2021]
                                if _rc == 0 {
                                    scalar __se_g = _se[ln_gdp_pc_ppp_2021]
                                    local b_lngdp = scalar(__b_g)
                                    local se_lngdp = scalar(__se_g)
                                    local p_lngdp = 2 * ttail(`df_r', abs(`b_lngdp' / `se_lngdp'))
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
                            ("`window'") ///
                            ("`model'") ///
                            (`ymin') ///
                            (`ymax') ///
                            (`candidate_obs') ///
                            (`candidate_countries') ///
                            (`missing_outcome_obs') ///
                            (`missing_sc_obs') ///
                            (`missing_fb_peak_obs') ///
                            (`missing_mobile_obs') ///
                            (`missing_gdp_obs') ///
                            (`missing_model_obs') ///
                            (`analysis_obs') ///
                            (`analysis_countries')

                        post `results' ///
                            ("`spec_id'") ///
                            ("`outcome'") ///
                            ("prevalence") ///
                            ("`age'") ///
                            (`age_start_val') ///
                            (`age_end_val') ///
                            ("`sex'") ///
                            ("`window'") ///
                            ("`model'") ///
                            ("`focal_var'") ///
                            ("`model_label'") ///
                            (`ymin') ///
                            (`ymax') ///
                            (`analysis_obs') ///
                            (`analysis_countries') ///
                            (`b_fb') ///
                            (`se_fb') ///
                            (`p_fb') ///
                            (`lo_fb') ///
                            (`hi_fb') ///
                            (`b_fb10') ///
                            (`se_fb10') ///
                            (`lo_fb10') ///
                            (`hi_fb10') ///
                            (`b_mobile') ///
                            (`se_mobile') ///
                            (`p_mobile') ///
                            (`b_int') ///
                            (`se_int') ///
                            (`p_int') ///
                            (`lo_int') ///
                            (`hi_int') ///
                            (`b_int10') ///
                            (`se_int10') ///
                            (`b_lngdp') ///
                            (`se_lngdp') ///
                            (`p_lngdp') ///
                            (`r2') ///
                            (`r2_within') ///
                            (`mean_outcome') ///
                            (`mean_fb_raw') ///
                            (`mean_fb_peak') ///
                            (`mean_mobile') ///
                            (`mean_int')

                    restore
                }
            }
        }
    }
}

postclose `results'
postclose `samples'

*******************************************************
* 5. Export result datasets
*******************************************************

use "`results_dta'", clear
gen byte sig_fb_5 = p_fb < . & p_fb <= 0.05
gen byte sig_int_5 = p_int < . & p_int <= 0.05
sort outcome age_start age_group sex window model_key
export delimited using "$regression_exports/twfe_009_statcounter_facebook_pilot_results.csv", replace
export delimited using "$tables/twfe_009_statcounter_facebook_pilot_results.csv", replace

preserve
    keep if age_group == "all_ages"
    sort outcome sex window model_key
    export delimited using "$regression_exports/twfe_009_statcounter_facebook_pilot_allages.csv", replace
    export delimited using "$tables/twfe_009_statcounter_facebook_pilot_allages.csv", replace
restore

preserve
    keep if inlist(age_group, "20_24", "25_29", "30_34", "35_39")
    sort outcome sex age_start window model_key
    export delimited using "$regression_exports/twfe_009_statcounter_facebook_pilot_age_sex.csv", replace
    export delimited using "$tables/twfe_009_statcounter_facebook_pilot_age_sex.csv", replace
restore

use "`samples_dta'", clear
sort outcome age_start age_group sex window model_key
export delimited using "$regression_exports/twfe_009_statcounter_facebook_pilot_samples.csv", replace
export delimited using "$tables/twfe_009_statcounter_facebook_pilot_samples.csv", replace

di as result "TWFE_009 StatCounter Facebook pilot complete. Review outputs in:"
di as result "  $tables/twfe_009_statcounter_exposure_summary.csv"
di as result "  $tables/twfe_009_statcounter_facebook_pilot_results.csv"
di as result "  $tables/twfe_009_statcounter_facebook_pilot_allages.csv"
di as result "  $tables/twfe_009_statcounter_facebook_pilot_age_sex.csv"
di as result "  $tables/twfe_009_statcounter_facebook_pilot_samples.csv"

log close

