* Social media, smartphones, and mental health
* Shared Stata setup
* Created: 2026-05-25

version 17
clear all
set more off
capture log close _all

capture confirm file "code/stata/00_setup.do"
if _rc {
    di as error "Run Stata from the project root before calling code/stata/00_setup.do."
    exit 601
}

global project "`c(pwd)'"
global code "$project/code/stata"
global data_raw "$project/data/raw"
global data_derived "$project/data/derived"
global data_analysis "$project/data/analysis"
global outputs "$project/outputs"
global logs "$project/outputs/logs"
global tables "$project/outputs/tables"
global figures "$project/outputs/figures"
global regression_exports "$project/outputs/regression_exports"

cap mkdir "$outputs"
cap mkdir "$logs"
cap mkdir "$tables"
cap mkdir "$figures"
cap mkdir "$regression_exports"
cap mkdir "$data_derived"
cap mkdir "$data_analysis"

local required_packages reghdfe ftools esttab csdid drdid
local missing_packages 0

foreach pkg of local required_packages {
    capture which `pkg'
    if _rc {
        di as error "Missing Stata package: `pkg'. Install with: ssc install `pkg', replace"
        local missing_packages = `missing_packages' + 1
    }
}

capture which csdid_plot
if _rc {
    di as text "Note: csdid_plot was not found. If event-study plots fail, update or reinstall csdid."
}

if `missing_packages' > 0 {
    di as error "Install missing packages before running analysis scripts."
    exit 199
}

di as result "Project setup complete: $project"


