# Data Sources

This note documents the source files used by the replication code and how they
are handled in the public package.

## IHME Global Burden of Disease

Main mental-health outcomes come from IHME Global Burden of Disease modeled
estimates by country, year, age group, sex, cause, measure, and metric. The
analysis uses depression and anxiety prevalence as primary outcomes, depression
incidence as a robustness outcome, and schizophrenia and unintentional injuries
as placebo outcomes.

Raw IHME/GBD files are not included in this public package. Users should obtain
the required exports directly from IHME and place them under `data/raw/gbd/`.

## ICT Exposure Data

The main exposure is mobile-cellular subscriptions per 100 people. Alternative
ICT exposures include internet users and fixed broadband subscriptions. The
working source files were based on ITU/World Bank/Our World in Data style
country-year ICT series.

The public package documents the expected local filenames in
`data/raw/ict_gdp/README.md`.

## GDP

GDP per capita is used as the main economic control. The working file used
PPP-adjusted GDP per capita in constant 2021 international dollars.

## StatCounter

StatCounter social-media data are used as auxiliary proxy-validation and
platform-ecology evidence. The StatCounter files measure platform shares among
social-media referrals/page views in the StatCounter network. They are not
measures of social-media use volume, time spent, app use, or population
exposure.

The StatCounter script downloads and reshapes those files.

