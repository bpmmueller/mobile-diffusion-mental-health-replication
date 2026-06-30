* Social media, smartphones, and mental health
* DID_017: internet and broadband treatment timing audit
* Created: 2026-06-20
*
* Scope:
* - Audits alternative ICT treatment timing for staggered DID designs.
* - Benchmark exposure: mobile subscriptions >= 75 per 100 people.
* - Alternative exposures: internet users and fixed broadband subscriptions.
* - Uses the same biennial clean-period mapping as DID_008-DID_016.
* - No treatment effects are estimated in this script.

version 17
clear all
set more off
set linesize 255
capture log close _all

do "code/stata/00_setup.do"

log using "$logs/46_did_ict_treatment_timing_audit.log", replace text

local panel_dta "$data_analysis/analysis_panel_long.dta"
local min_year 2000
local max_year 2019
local target_cohort 2012

capture confirm file "`panel_dta'"
if _rc {
    di as error "Analysis panel Stata file not found: `panel_dta'"
    di as error "Run code/stata/03_import_analysis_panel.do first, or rebuild the analysis panel."
    exit 601
}

di as text "DID_017: internet and broadband treatment timing audit"
di as text "Started: $S_DATE $S_TIME"

*******************************************************
* 1. Prepare unique country-year ICT exposure panel
*******************************************************

use "`panel_dta'", clear

keep iso3 canonical_country year mobile_cell_subs_per100 internet_users_pct ///
    fixed_broadband_subs_per100 ln_gdp_pc_ppp_2021
drop if missing(iso3) | missing(year)
bysort iso3 year: keep if _n == 1
sort iso3 year

tempfile country_year_base timing_all cohort_counts window_support event_support
tempfile g2012_list g2012_support g2012_country_support
save "`country_year_base'", replace

*******************************************************
* 2. Initialize audit datasets
*******************************************************

clear
set obs 0
gen str16 exposure = ""
gen str32 exposure_var = ""
gen str80 exposure_label = ""
gen double threshold = .
gen str12 threshold_label = ""
gen str3 iso3 = ""
gen str80 canonical_country = ""
gen int first_persist_year = .
gen int treat_pair_start = .
gen byte first_treat_second_year = .
gen int drop_transition_period = .
gen int g_persist_period = .
gen str32 timing_status = ""
gen double exposure_2000 = .
gen double exposure_2005 = .
gen double exposure_2010 = .
gen double exposure_2012 = .
gen double exposure_2019 = .
gen double max_exposure_2019 = .
save "`timing_all'", replace

clear
set obs 0
gen str16 exposure = ""
gen str32 exposure_var = ""
gen str80 exposure_label = ""
gen double threshold = .
gen str12 threshold_label = ""
gen str24 window = ""
gen int year_min = .
gen int year_max = .
gen int event_time = .
gen int n_country_years = .
gen int n_countries = .
gen int n_usable_country_years = .
save "`event_support'", replace

clear
set obs 0
gen str16 exposure = ""
gen str32 exposure_var = ""
gen str80 exposure_label = ""
gen double threshold = .
gen str12 threshold_label = ""
gen str24 age_std = ""
gen double age_start = .
gen double age_end = .
gen int n_sample_countries = .
gen int n_g2012_countries = .
gen int n_eff_g2012_countries = .
save "`g2012_support'", replace

clear
set obs 0
gen str16 exposure = ""
gen str32 exposure_var = ""
gen str80 exposure_label = ""
gen double threshold = .
gen str12 threshold_label = ""
gen str24 age_std = ""
gen double age_start = .
gen double age_end = .
gen str3 iso3 = ""
gen str80 canonical_country = ""
gen int first_persist_year = .
gen int g_persist_period = .
gen byte has_pre_g = .
gen byte has_post_g = .
gen byte first_att_support = .
save "`g2012_country_support'", replace

*******************************************************
* 3. Build treatment timing for each exposure-threshold
*******************************************************

local exposure_list mobile internet broadband
local mobile_var "mobile_cell_subs_per100"
local mobile_label "Mobile cellular subscriptions per 100 people"
local mobile_thresholds 75
local internet_var "internet_users_pct"
local internet_label "Individuals using Internet (% population)"
local internet_thresholds 25 50 75
local broadband_var "fixed_broadband_subs_per100"
local broadband_label "Fixed broadband subscriptions per 100 people"
local broadband_thresholds 5 10 20

foreach exposure of local exposure_list {

    local exposure_var "``exposure'_var'"
    local exposure_label "``exposure'_label'"
    local thresholds "``exposure'_thresholds'"

    use "`country_year_base'", clear
    capture confirm variable `exposure_var'
    if _rc {
        di as error "Variable not found, skipping `exposure': `exposure_var'"
        continue
    }

    foreach threshold of local thresholds {

        di as text "Building timing: exposure=`exposure', threshold=`threshold'"

        use "`country_year_base'", clear
        sort iso3 year

        gen double exposure_value = `exposure_var'
        gen byte above_threshold = exposure_value >= `threshold' if !missing(exposure_value)
        replace above_threshold = 0 if missing(above_threshold)

        bysort iso3 (year): gen byte persist_start = ///
            above_threshold == 1 & above_threshold[_n + 1] == 1 & year[_n + 1] == year + 1
        replace persist_start = 0 if missing(persist_start)

        gen int persist_year_tmp = year if persist_start == 1
        gen double exposure_2000_tmp = exposure_value if year == 2000
        gen double exposure_2005_tmp = exposure_value if year == 2005
        gen double exposure_2010_tmp = exposure_value if year == 2010
        gen double exposure_2012_tmp = exposure_value if year == 2012
        gen double exposure_2019_tmp = exposure_value if year == 2019
        gen double exposure_thru_2019_tmp = exposure_value if year <= 2019

        bysort iso3: egen first_persist_year = min(persist_year_tmp)
        bysort iso3: egen exposure_2000 = max(exposure_2000_tmp)
        bysort iso3: egen exposure_2005 = max(exposure_2005_tmp)
        bysort iso3: egen exposure_2010 = max(exposure_2010_tmp)
        bysort iso3: egen exposure_2012 = max(exposure_2012_tmp)
        bysort iso3: egen exposure_2019 = max(exposure_2019_tmp)
        bysort iso3: egen max_exposure_2019 = max(exposure_thru_2019_tmp)

        bysort iso3 (year): keep if _n == 1
        keep iso3 canonical_country first_persist_year exposure_2000 exposure_2005 ///
            exposure_2010 exposure_2012 exposure_2019 max_exposure_2019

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

        gen str32 timing_status = "treated_clean_period"
        replace timing_status = "never_or_no_clean_post" if g_persist_period == 0
        replace timing_status = "no_clean_preperiod" if missing(g_persist_period)

        gen str16 exposure = "`exposure'"
        gen str32 exposure_var = "`exposure_var'"
        gen str80 exposure_label = "`exposure_label'"
        gen double threshold = `threshold'
        gen str12 threshold_label = string(`threshold', "%9.0g")

        order exposure exposure_var exposure_label threshold threshold_label iso3 canonical_country ///
            first_persist_year treat_pair_start first_treat_second_year drop_transition_period ///
            g_persist_period timing_status exposure_2000 exposure_2005 exposure_2010 ///
            exposure_2012 exposure_2019 max_exposure_2019

        append using "`timing_all'"
        sort exposure threshold iso3
        save "`timing_all'", replace
    }
}

use "`timing_all'", clear
sort exposure threshold g_persist_period iso3
export delimited using "$regression_exports/did_017_ict_treatment_country_timing.csv", replace
export delimited using "$tables/did_017_ict_treatment_country_timing.csv", replace
save "$regression_exports/did_017_ict_treatment_country_timing.dta", replace

*******************************************************
* 4. Cohort-count and G2012 country-list exports
*******************************************************

use "`timing_all'", clear
gen byte one_country = 1
collapse (sum) n_countries = one_country, ///
    by(exposure exposure_var exposure_label threshold threshold_label timing_status g_persist_period)
sort exposure threshold timing_status g_persist_period
save "`cohort_counts'", replace
export delimited using "$regression_exports/did_017_ict_treatment_cohort_counts.csv", replace
export delimited using "$tables/did_017_ict_treatment_cohort_counts.csv", replace

use "`timing_all'", clear
keep if g_persist_period == `target_cohort'
sort exposure threshold iso3
save "`g2012_list'", replace
export delimited using "$regression_exports/did_017_ict_treatment_g2012_country_list.csv", replace
export delimited using "$tables/did_017_ict_treatment_g2012_country_list.csv", replace

*******************************************************
* 5. Window support
*******************************************************

use "`timing_all'", clear
expand 2
bysort exposure threshold iso3: gen byte window_id = _n
gen str24 window = cond(window_id == 1, "era_2000_2019", "era_2005_2019")
gen int year_min = cond(window_id == 1, 2000, 2005)
gen int year_max = 2019

gen byte treated_in_window = g_persist_period > 0 & inrange(g_persist_period, year_min, year_max)
gen byte control_by_window_end = g_persist_period == 0
gen byte no_clean_preperiod = missing(g_persist_period)
gen byte not_yet_at_window_start = g_persist_period == 0 | missing(g_persist_period) | g_persist_period >= year_min
gen byte treated_with_3pre = treated_in_window == 1 & g_persist_period - year_min >= 3
gen byte treated_with_5pre = treated_in_window == 1 & g_persist_period - year_min >= 5
gen byte treated_with_3post = treated_in_window == 1 & year_max - g_persist_period >= 3
gen byte treated_with_5post = treated_in_window == 1 & year_max - g_persist_period >= 5
gen byte treated_with_3pre_3post = treated_with_3pre == 1 & treated_with_3post == 1
gen byte treated_with_5pre_5post = treated_with_5pre == 1 & treated_with_5post == 1
gen byte g2012_country = g_persist_period == `target_cohort'
gen byte one_country = 1

collapse ///
    (sum) n_countries = one_country ///
    (sum) n_treated_in_window = treated_in_window ///
          n_control_by_window_end = control_by_window_end ///
          n_no_clean_preperiod = no_clean_preperiod ///
          n_not_yet_at_window_start = not_yet_at_window_start ///
          n_treated_with_3pre = treated_with_3pre ///
          n_treated_with_5pre = treated_with_5pre ///
          n_treated_with_3post = treated_with_3post ///
          n_treated_with_5post = treated_with_5post ///
          n_treated_with_3pre_3post = treated_with_3pre_3post ///
          n_treated_with_5pre_5post = treated_with_5pre_5post ///
          n_g2012_countries = g2012_country, ///
    by(exposure exposure_var exposure_label threshold threshold_label window year_min year_max)

sort exposure threshold window
save "`window_support'", replace
export delimited using "$regression_exports/did_017_ict_treatment_window_support.csv", replace
export delimited using "$tables/did_017_ict_treatment_window_support.csv", replace

*******************************************************
* 6. Event-time support among treated cohorts
*******************************************************

foreach exposure of local exposure_list {

    local exposure_var "``exposure'_var'"
    local exposure_label "``exposure'_label'"
    local thresholds "``exposure'_thresholds'"

    foreach threshold of local thresholds {

        use "`timing_all'", clear
        keep if exposure == "`exposure'" & threshold == `threshold'
        keep iso3 g_persist_period
        tempfile timing_subset
        save "`timing_subset'", replace

        foreach window in era_2000_2019 era_2005_2019 {
            if "`window'" == "era_2000_2019" {
                local ymin = 2000
                local ymax = 2019
            }
            else if "`window'" == "era_2005_2019" {
                local ymin = 2005
                local ymax = 2019
            }

            use "`country_year_base'", clear
            merge m:1 iso3 using "`timing_subset'", keep(match) nogen
            keep if inrange(year, `ymin', `ymax')
            keep if g_persist_period > 0 & !missing(g_persist_period)

            count
            if r(N) == 0 {
                clear
                set obs 1
                gen str16 exposure = "`exposure'"
                gen str32 exposure_var = "`exposure_var'"
                gen str80 exposure_label = "`exposure_label'"
                gen double threshold = `threshold'
                gen str12 threshold_label = string(`threshold', "%9.0g")
                gen str24 window = "`window'"
                gen int year_min = `ymin'
                gen int year_max = `ymax'
                gen int event_time = .
                gen int n_country_years = 0
                gen int n_countries = 0
                gen int n_usable_country_years = 0
                append using "`event_support'"
                sort exposure threshold window event_time
                save "`event_support'", replace
                continue
            }

            gen int event_time = year - g_persist_period
            keep if inrange(event_time, -10, 10)

            gen byte usable_country_year = !missing(`exposure_var', ln_gdp_pc_ppp_2021)
            bysort event_time iso3: gen byte country_tag = _n == 1

            collapse ///
                (count) n_country_years = year ///
                (sum) n_countries = country_tag ///
                      n_usable_country_years = usable_country_year, ///
                by(event_time)

            gen str16 exposure = "`exposure'"
            gen str32 exposure_var = "`exposure_var'"
            gen str80 exposure_label = "`exposure_label'"
            gen double threshold = `threshold'
            gen str12 threshold_label = string(`threshold', "%9.0g")
            gen str24 window = "`window'"
            gen int year_min = `ymin'
            gen int year_max = `ymax'

            order exposure exposure_var exposure_label threshold threshold_label window ///
                year_min year_max event_time n_country_years n_countries n_usable_country_years

            append using "`event_support'"
            sort exposure threshold window event_time
            save "`event_support'", replace
        }
    }
}

use "`event_support'", clear
sort exposure threshold window event_time
export delimited using "$regression_exports/did_017_ict_treatment_event_support.csv", replace
export delimited using "$tables/did_017_ict_treatment_event_support.csv", replace

*******************************************************
* 7. G2012 female-depression effective-support check
*******************************************************

foreach exposure of local exposure_list {

    local exposure_var "``exposure'_var'"
    local exposure_label "``exposure'_label'"
    local thresholds "``exposure'_thresholds'"

    foreach threshold of local thresholds {

        use "`timing_all'", clear
        keep if exposure == "`exposure'" & threshold == `threshold'
        keep iso3 first_persist_year first_treat_second_year drop_transition_period g_persist_period
        tempfile timing_subset
        save "`timing_subset'", replace

        use "`panel_dta'", clear
        keep if cause_std == "depression"
        keep if measure_std == "prevalence"
        keep if metric_std == "percent"
        keep if sex_std == "female"
        keep if inlist(age_std, "25_29", "30_34", "35_39")
        keep if inrange(year, `min_year', `max_year')
        drop if missing(iso3) | missing(year)

        merge m:1 iso3 using "`timing_subset'", keep(match) nogen

        gen double outcome_pp = val * 100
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
            (firstnm) g_persist_period first_persist_year, ///
            by(age_std iso3 canonical_country period_start period_end)

        gen byte complete_pair = n_outcome_years == 2 & n_gdp_years == 2
        encode iso3, gen(country_id)

        gen byte sample_did = complete_pair == 1 & mixed_transition_period == 0 & ///
            !missing(outcome_pp, ln_gdp_pc_ppp_2021, country_id, period_start, g_persist_period)

        gen byte pre_for_g = sample_did == 1 & period_start == g_persist_period - 2 ///
            & g_persist_period > 0 & g_persist_period < .
        gen byte post_at_g = sample_did == 1 & period_start == g_persist_period ///
            & g_persist_period > 0 & g_persist_period < .
        bysort age_std iso3: egen has_pre_g = max(pre_for_g)
        bysort age_std iso3: egen has_post_g = max(post_at_g)

        gen byte g2012_country = g_persist_period == `target_cohort'
        gen byte first_att_support = has_pre_g == 1 & has_post_g == 1 & g2012_country == 1

        collapse ///
            (max) sample_country=sample_did ///
                  g2012_country first_att_support has_pre_g has_post_g ///
            (firstnm) age_start age_end first_persist_year g_persist_period, ///
            by(age_std iso3 canonical_country)

        preserve
            gen str16 exposure = "`exposure'"
            gen str32 exposure_var = "`exposure_var'"
            gen str80 exposure_label = "`exposure_label'"
            gen double threshold = `threshold'
            gen str12 threshold_label = string(`threshold', "%9.0g")
            keep if g2012_country == 1
            keep exposure exposure_var exposure_label threshold threshold_label age_std age_start age_end ///
                iso3 canonical_country first_persist_year g_persist_period has_pre_g has_post_g first_att_support
            append using "`g2012_country_support'"
            sort exposure threshold age_std iso3
            save "`g2012_country_support'", replace
        restore

        collapse ///
            (sum) n_sample_countries = sample_country ///
                  n_g2012_countries = g2012_country ///
                  n_eff_g2012_countries = first_att_support, ///
            by(age_std age_start age_end)

        gen str16 exposure = "`exposure'"
        gen str32 exposure_var = "`exposure_var'"
        gen str80 exposure_label = "`exposure_label'"
        gen double threshold = `threshold'
        gen str12 threshold_label = string(`threshold', "%9.0g")

        order exposure exposure_var exposure_label threshold threshold_label age_std age_start age_end ///
            n_sample_countries n_g2012_countries n_eff_g2012_countries

        append using "`g2012_support'"
        sort exposure threshold age_std
        save "`g2012_support'", replace
    }
}

use "`g2012_support'", clear
sort exposure threshold age_start
export delimited using "$regression_exports/did_017_ict_treatment_g2012_female_depression_support.csv", replace
export delimited using "$tables/did_017_ict_treatment_g2012_female_depression_support.csv", replace

use "`g2012_country_support'", clear
sort exposure threshold age_start iso3
export delimited using "$regression_exports/did_017_ict_treatment_g2012_female_depression_country_support.csv", replace
export delimited using "$tables/did_017_ict_treatment_g2012_female_depression_country_support.csv", replace

di as result "DID_017 ICT treatment timing audit complete. Review outputs in:"
di as result "  $tables/did_017_ict_treatment_country_timing.csv"
di as result "  $tables/did_017_ict_treatment_cohort_counts.csv"
di as result "  $tables/did_017_ict_treatment_window_support.csv"
di as result "  $tables/did_017_ict_treatment_event_support.csv"
di as result "  $tables/did_017_ict_treatment_g2012_country_list.csv"
di as result "  $tables/did_017_ict_treatment_g2012_female_depression_support.csv"
di as result "  $tables/did_017_ict_treatment_g2012_female_depression_country_support.csv"

log close

