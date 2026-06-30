"""Audit the merged long panel and create descriptive coverage tables.

Run from the project root:

    python code/python/04_panel_audit_descriptive_tables.py

The script writes coverage tables and a compact Markdown report. It does not
define an estimation sample, create treatment timing, interpolate source data,
or run regressions.
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Iterable, List

import pandas as pd


PROJECT = Path(__file__).resolve().parents[2]
ANALYSIS = PROJECT / "data" / "analysis"
DERIVED = PROJECT / "data" / "derived"
LOGS = PROJECT / "outputs" / "logs"
TABLES = PROJECT / "outputs" / "tables"

PANEL_CSV = ANALYSIS / "analysis_panel_long.csv"
CROSSWALK_CSV = DERIVED / "country_crosswalk_gbd_ict_gdp.csv"

OVERVIEW_CSV = TABLES / "panel_audit_overview.csv"
COUNTRY_STATUS_CSV = TABLES / "panel_audit_country_data_status.csv"
OUTCOME_COVERAGE_CSV = TABLES / "panel_audit_outcome_coverage.csv"
AGE_SEX_COVERAGE_CSV = TABLES / "panel_audit_age_sex_coverage.csv"
AGE_GROUPS_CSV = TABLES / "panel_audit_age_groups.csv"
YEAR_SOURCE_COVERAGE_CSV = TABLES / "panel_audit_year_source_coverage.csv"
COUNTRY_SOURCE_COVERAGE_CSV = TABLES / "panel_audit_country_source_coverage.csv"
REPORT_MD = TABLES / "panel_audit_report.md"
SUMMARY_JSON = LOGS / "04_panel_audit_descriptive_tables_summary.json"

PANEL_COLUMNS = [
    "source_group",
    "outcome_family",
    "gbd_location_key",
    "year",
    "sex_std",
    "age_std",
    "age_start",
    "age_end",
    "cause_std",
    "measure_std",
    "metric_std",
    "val",
    "upper",
    "lower",
    "iso3",
    "canonical_country",
    "has_ict_country",
    "has_gdp_country",
    "country_data_status",
    "country_match_method",
    "fixed_tel_subs_per100",
    "fixed_broadband_subs_per100",
    "mobile_cell_subs_per100",
    "internet_users_pct",
    "ict_year_in_source",
    "gdp_pc_ppp_2021",
    "ln_gdp_pc_ppp_2021",
    "gdp_year_in_source",
]

SOURCE_NUMERIC_VARS = [
    "fixed_tel_subs_per100",
    "fixed_broadband_subs_per100",
    "mobile_cell_subs_per100",
    "internet_users_pct",
    "gdp_pc_ppp_2021",
    "ln_gdp_pc_ppp_2021",
]


def nonmissing(series: pd.Series) -> int:
    return int(series.notna().sum())


def unique_nonmissing(series: pd.Series) -> int:
    clean = series.replace("", pd.NA).dropna()
    return int(clean.nunique())


def pct(numerator: int | float, denominator: int | float) -> float:
    if denominator == 0:
        return 0.0
    return round(100 * float(numerator) / float(denominator), 2)


def safe_year(series: pd.Series, reducer: str) -> object:
    clean = pd.to_numeric(series, errors="coerce").dropna()
    if clean.empty:
        return ""
    if reducer == "min":
        return int(clean.min())
    if reducer == "max":
        return int(clean.max())
    raise ValueError(reducer)


def first_nonmissing_year(group: pd.DataFrame, variable: str) -> object:
    years = group.loc[group[variable].notna(), "year"]
    if years.empty:
        return ""
    return int(years.min())


def last_nonmissing_year(group: pd.DataFrame, variable: str) -> object:
    years = group.loc[group[variable].notna(), "year"]
    if years.empty:
        return ""
    return int(years.max())


def join_values(values: Iterable[object]) -> str:
    clean = sorted({str(value) for value in values if pd.notna(value) and str(value) != ""})
    return " | ".join(clean)


def round_float(value: object, digits: int = 3) -> object:
    if pd.isna(value):
        return ""
    return round(float(value), digits)


def cast_int_columns(df: pd.DataFrame, columns: List[str]) -> pd.DataFrame:
    out = df.copy()
    for column in columns:
        if column in out.columns:
            out[column] = pd.to_numeric(out[column], errors="coerce").round().astype("Int64")
    return out


def markdown_table(df: pd.DataFrame, max_rows: int = 20) -> str:
    if df.empty:
        return "_No rows._"

    shown = df.head(max_rows).copy()
    shown = shown.fillna("")
    headers = [str(col) for col in shown.columns]
    lines = [
        "| " + " | ".join(headers) + " |",
        "| " + " | ".join(["---"] * len(headers)) + " |",
    ]
    for _, row in shown.iterrows():
        values = [str(row[col]).replace("|", "/") for col in shown.columns]
        lines.append("| " + " | ".join(values) + " |")
    if len(df) > max_rows:
        lines.append(f"\n_Showing {max_rows} of {len(df)} rows._")
    return "\n".join(lines)


def load_panel() -> pd.DataFrame:
    panel = pd.read_csv(PANEL_CSV, usecols=PANEL_COLUMNS)
    panel["year"] = pd.to_numeric(panel["year"], errors="coerce").astype("Int64")
    for variable in ["age_start", "age_end", "val", "upper", "lower", *SOURCE_NUMERIC_VARS]:
        panel[variable] = pd.to_numeric(panel[variable], errors="coerce")
    for variable in ["has_ict_country", "has_gdp_country", "ict_year_in_source", "gdp_year_in_source"]:
        panel[variable] = pd.to_numeric(panel[variable], errors="coerce").fillna(0).astype(int)
    return panel


def make_country_year(panel: pd.DataFrame) -> tuple[pd.DataFrame, int]:
    country_year_cols = [
        "iso3",
        "canonical_country",
        "year",
        "country_data_status",
        "has_ict_country",
        "has_gdp_country",
        "fixed_tel_subs_per100",
        "fixed_broadband_subs_per100",
        "mobile_cell_subs_per100",
        "internet_users_pct",
        "ict_year_in_source",
        "gdp_pc_ppp_2021",
        "ln_gdp_pc_ppp_2021",
        "gdp_year_in_source",
    ]
    distinct = panel[country_year_cols].drop_duplicates()
    duplicate_country_year_rows = int(distinct.duplicated(["iso3", "year"], keep=False).sum())
    country_year = distinct.drop_duplicates(["iso3", "year"], keep="first").copy()
    return country_year, duplicate_country_year_rows


def build_overview(panel: pd.DataFrame, crosswalk: pd.DataFrame, country_year: pd.DataFrame, cy_duplicates: int) -> pd.DataFrame:
    key_vars = ["iso3", "year", "sex_std", "age_std", "cause_std", "measure_std", "metric_std"]
    duplicate_keys = int(panel.duplicated(key_vars, keep=False).sum())
    missing_iso3 = int(panel["iso3"].replace("", pd.NA).isna().sum())
    rows = [
        ("panel_rows", len(panel), "Rows in data/analysis/analysis_panel_long.csv"),
        ("iso3_countries", unique_nonmissing(panel["iso3"]), "Distinct harmonized ISO3 codes"),
        ("gbd_location_keys", unique_nonmissing(panel["gbd_location_key"]), "Distinct GBD location keys"),
        ("country_years", len(country_year), "Unique ISO3-year rows"),
        ("min_year", int(panel["year"].min()), "Minimum GBD year"),
        ("max_year", int(panel["year"].max()), "Maximum GBD year"),
        ("causes", unique_nonmissing(panel["cause_std"]), "Distinct standardized causes"),
        ("measures", unique_nonmissing(panel["measure_std"]), "Distinct standardized measures"),
        ("sex_categories", unique_nonmissing(panel["sex_std"]), "Distinct standardized sex categories"),
        ("age_groups", unique_nonmissing(panel["age_std"]), "Distinct standardized age groups"),
        ("missing_iso3_rows", missing_iso3, "Rows without harmonized ISO3"),
        ("duplicate_analysis_key_rows", duplicate_keys, "Duplicate rows by ISO3-year-sex-age-cause-measure-metric"),
        ("duplicate_country_year_source_rows", cy_duplicates, "Distinct source values with duplicate ISO3-year rows"),
        ("crosswalk_rows", len(crosswalk), "Rows in country crosswalk"),
        ("crosswalk_unmapped_keys", int(crosswalk["iso3"].replace("", pd.NA).isna().sum()), "GBD keys without ISO3"),
        ("country_years_with_ict_row", int(country_year["ict_year_in_source"].sum()), "Unique ISO3-years with ICT row"),
        ("country_years_with_mobile", nonmissing(country_year["mobile_cell_subs_per100"]), "Unique ISO3-years with mobile subscriptions"),
        ("country_years_with_internet", nonmissing(country_year["internet_users_pct"]), "Unique ISO3-years with internet users"),
        ("country_years_with_broadband", nonmissing(country_year["fixed_broadband_subs_per100"]), "Unique ISO3-years with fixed broadband"),
        ("country_years_with_gdp", nonmissing(country_year["gdp_pc_ppp_2021"]), "Unique ISO3-years with GDP"),
    ]
    return pd.DataFrame(rows, columns=["item", "value", "notes"])


def build_country_status(crosswalk: pd.DataFrame, panel: pd.DataFrame) -> pd.DataFrame:
    panel_counts = (
        panel.groupby("country_data_status", dropna=False)
        .agg(panel_rows=("country_data_status", "size"), iso3_countries=("iso3", unique_nonmissing))
        .reset_index()
    )
    crosswalk_counts = (
        crosswalk.groupby("country_data_status", dropna=False)
        .agg(gbd_location_keys=("gbd_location_key", "nunique"))
        .reset_index()
    )
    return crosswalk_counts.merge(panel_counts, on="country_data_status", how="outer").fillna(0)


def coverage_for_group(group: pd.DataFrame) -> pd.Series:
    rows = len(group)
    sex_categories = unique_nonmissing(group["sex_std"]) if "sex_std" in group.columns else 1
    age_groups = unique_nonmissing(group["age_std"]) if "age_std" in group.columns else 1
    return pd.Series(
        {
            "rows": rows,
            "iso3_countries": unique_nonmissing(group["iso3"]),
            "gbd_location_keys": unique_nonmissing(group["gbd_location_key"]),
            "min_year": int(group["year"].min()),
            "max_year": int(group["year"].max()),
            "sex_categories": sex_categories,
            "age_groups": age_groups,
            "rows_with_val": nonmissing(group["val"]),
            "rows_with_upper": nonmissing(group["upper"]),
            "rows_with_lower": nonmissing(group["lower"]),
            "rows_with_ict_year": int(group["ict_year_in_source"].sum()),
            "rows_with_mobile": nonmissing(group["mobile_cell_subs_per100"]),
            "pct_rows_with_mobile": pct(nonmissing(group["mobile_cell_subs_per100"]), rows),
            "rows_with_internet": nonmissing(group["internet_users_pct"]),
            "pct_rows_with_internet": pct(nonmissing(group["internet_users_pct"]), rows),
            "rows_with_broadband": nonmissing(group["fixed_broadband_subs_per100"]),
            "pct_rows_with_broadband": pct(nonmissing(group["fixed_broadband_subs_per100"]), rows),
            "rows_with_gdp": nonmissing(group["gdp_pc_ppp_2021"]),
            "pct_rows_with_gdp": pct(nonmissing(group["gdp_pc_ppp_2021"]), rows),
        }
    )


def build_outcome_coverage(panel: pd.DataFrame) -> pd.DataFrame:
    return (
        panel.groupby(["outcome_family", "cause_std", "measure_std"], dropna=False)
        .apply(coverage_for_group)
        .reset_index()
        .sort_values(["outcome_family", "cause_std", "measure_std"])
    )


def build_age_sex_coverage(panel: pd.DataFrame) -> pd.DataFrame:
    return (
        panel.groupby(["cause_std", "measure_std", "sex_std", "age_std"], dropna=False)
        .apply(coverage_for_group)
        .reset_index()
        .sort_values(["cause_std", "measure_std", "sex_std", "age_std"])
    )


def build_age_groups(panel: pd.DataFrame) -> pd.DataFrame:
    return (
        panel.groupby(["cause_std", "measure_std", "age_std"], dropna=False)
        .agg(
            rows=("age_std", "size"),
            iso3_countries=("iso3", unique_nonmissing),
            sex_categories=("sex_std", unique_nonmissing),
            min_age_start=("age_start", "min"),
            max_age_end=("age_end", "max"),
            min_year=("year", "min"),
            max_year=("year", "max"),
        )
        .reset_index()
        .sort_values(["cause_std", "measure_std", "age_std"])
    )


def build_year_source_coverage(country_year: pd.DataFrame) -> pd.DataFrame:
    rows = []
    for year, group in country_year.groupby("year", dropna=False):
        total = len(group)
        rows.append(
            {
                "year": int(year),
                "iso3_countries": total,
                "countries_with_ict_row": int(group["ict_year_in_source"].sum()),
                "countries_with_mobile": nonmissing(group["mobile_cell_subs_per100"]),
                "pct_countries_with_mobile": pct(nonmissing(group["mobile_cell_subs_per100"]), total),
                "countries_with_internet": nonmissing(group["internet_users_pct"]),
                "pct_countries_with_internet": pct(nonmissing(group["internet_users_pct"]), total),
                "countries_with_broadband": nonmissing(group["fixed_broadband_subs_per100"]),
                "pct_countries_with_broadband": pct(nonmissing(group["fixed_broadband_subs_per100"]), total),
                "countries_with_gdp": nonmissing(group["gdp_pc_ppp_2021"]),
                "pct_countries_with_gdp": pct(nonmissing(group["gdp_pc_ppp_2021"]), total),
                "mean_mobile_subs_per100": round_float(group["mobile_cell_subs_per100"].mean(), 3),
                "median_mobile_subs_per100": round_float(group["mobile_cell_subs_per100"].median(), 3),
                "mean_internet_users_pct": round_float(group["internet_users_pct"].mean(), 3),
                "mean_gdp_pc_ppp_2021": round_float(group["gdp_pc_ppp_2021"].mean(), 2),
            }
        )
    return pd.DataFrame(rows).sort_values("year")


def build_country_source_coverage(country_year: pd.DataFrame) -> pd.DataFrame:
    rows = []
    for (iso3, country), group in country_year.groupby(["iso3", "canonical_country"], dropna=False):
        group = group.sort_values("year")
        rows.append(
            {
                "iso3": iso3,
                "canonical_country": country,
                "country_data_status": join_values(group["country_data_status"]),
                "first_panel_year": int(group["year"].min()),
                "last_panel_year": int(group["year"].max()),
                "panel_years": len(group),
                "years_with_ict_row": int(group["ict_year_in_source"].sum()),
                "years_with_mobile": nonmissing(group["mobile_cell_subs_per100"]),
                "first_mobile_year": first_nonmissing_year(group, "mobile_cell_subs_per100"),
                "last_mobile_year": last_nonmissing_year(group, "mobile_cell_subs_per100"),
                "max_mobile_subs_per100": round_float(group["mobile_cell_subs_per100"].max(), 3),
                "years_with_internet": nonmissing(group["internet_users_pct"]),
                "years_with_broadband": nonmissing(group["fixed_broadband_subs_per100"]),
                "years_with_fixed_tel": nonmissing(group["fixed_tel_subs_per100"]),
                "years_with_gdp": nonmissing(group["gdp_pc_ppp_2021"]),
            }
        )
    return pd.DataFrame(rows).sort_values(["canonical_country", "iso3"])


def write_report(
    overview: pd.DataFrame,
    country_status: pd.DataFrame,
    outcome_coverage: pd.DataFrame,
    year_source_coverage: pd.DataFrame,
    country_source_coverage: pd.DataFrame,
) -> None:
    selected_years = year_source_coverage[
        year_source_coverage["year"].isin([1990, 1995, 2000, 2005, 2010, 2015, 2020, 2021])
    ]
    no_source = country_source_coverage[
        country_source_coverage["country_data_status"].astype(str).str.contains("no_ict_gdp", na=False)
    ][["iso3", "canonical_country", "country_data_status", "years_with_mobile", "years_with_gdp"]]

    text = [
        "# Panel Audit Report",
        "",
        "Created: 2026-06-16",
        "",
        "This report summarizes data coverage in the merged long panel. It is not an estimation-sample definition and does not report regression results.",
        "",
        "## Overview",
        "",
        markdown_table(overview),
        "",
        "## Country Data Status",
        "",
        markdown_table(country_status),
        "",
        "## Outcome Coverage",
        "",
        markdown_table(outcome_coverage),
        "",
        "## Year-Level Source Coverage",
        "",
        markdown_table(selected_years),
        "",
        "## Countries Without ICT or GDP Source Rows",
        "",
        markdown_table(no_source),
        "",
        "Full CSV tables are in `outputs/tables/`.",
    ]
    REPORT_MD.write_text("\n".join(text), encoding="utf-8")


def main() -> None:
    TABLES.mkdir(parents=True, exist_ok=True)
    LOGS.mkdir(parents=True, exist_ok=True)

    print("Reading merged panel...", flush=True)
    panel = load_panel()
    crosswalk = pd.read_csv(CROSSWALK_CSV)
    country_year, cy_duplicates = make_country_year(panel)

    print("Building audit tables...", flush=True)
    overview = build_overview(panel, crosswalk, country_year, cy_duplicates)
    country_status = build_country_status(crosswalk, panel)
    outcome_coverage = build_outcome_coverage(panel)
    age_sex_coverage = build_age_sex_coverage(panel)
    age_groups = build_age_groups(panel)
    year_source_coverage = build_year_source_coverage(country_year)
    country_source_coverage = build_country_source_coverage(country_year)

    count_columns = [
        "rows",
        "iso3_countries",
        "gbd_location_keys",
        "min_year",
        "max_year",
        "sex_categories",
        "age_groups",
        "rows_with_val",
        "rows_with_upper",
        "rows_with_lower",
        "rows_with_ict_year",
        "rows_with_mobile",
        "rows_with_internet",
        "rows_with_broadband",
        "rows_with_gdp",
        "panel_rows",
    ]
    outcome_coverage = cast_int_columns(outcome_coverage, count_columns)
    age_sex_coverage = cast_int_columns(age_sex_coverage, count_columns)
    age_groups = cast_int_columns(
        age_groups,
        ["rows", "iso3_countries", "sex_categories", "min_age_start", "max_age_end", "min_year", "max_year"],
    )
    year_source_coverage = cast_int_columns(
        year_source_coverage,
        [
            "year",
            "iso3_countries",
            "countries_with_ict_row",
            "countries_with_mobile",
            "countries_with_internet",
            "countries_with_broadband",
            "countries_with_gdp",
        ],
    )
    country_status = cast_int_columns(country_status, ["gbd_location_keys", "panel_rows", "iso3_countries"])
    country_source_coverage = cast_int_columns(
        country_source_coverage,
        [
            "first_panel_year",
            "last_panel_year",
            "panel_years",
            "years_with_ict_row",
            "years_with_mobile",
            "first_mobile_year",
            "last_mobile_year",
            "years_with_internet",
            "years_with_broadband",
            "years_with_fixed_tel",
            "years_with_gdp",
        ],
    )

    print("Writing tables...", flush=True)
    overview.to_csv(OVERVIEW_CSV, index=False, encoding="utf-8")
    country_status.to_csv(COUNTRY_STATUS_CSV, index=False, encoding="utf-8")
    outcome_coverage.to_csv(OUTCOME_COVERAGE_CSV, index=False, encoding="utf-8")
    age_sex_coverage.to_csv(AGE_SEX_COVERAGE_CSV, index=False, encoding="utf-8")
    age_groups.to_csv(AGE_GROUPS_CSV, index=False, encoding="utf-8")
    year_source_coverage.to_csv(YEAR_SOURCE_COVERAGE_CSV, index=False, encoding="utf-8")
    country_source_coverage.to_csv(COUNTRY_SOURCE_COVERAGE_CSV, index=False, encoding="utf-8")
    write_report(overview, country_status, outcome_coverage, year_source_coverage, country_source_coverage)

    summary = {
        "outputs": {
            "overview": str(OVERVIEW_CSV),
            "country_data_status": str(COUNTRY_STATUS_CSV),
            "outcome_coverage": str(OUTCOME_COVERAGE_CSV),
            "age_sex_coverage": str(AGE_SEX_COVERAGE_CSV),
            "age_groups": str(AGE_GROUPS_CSV),
            "year_source_coverage": str(YEAR_SOURCE_COVERAGE_CSV),
            "country_source_coverage": str(COUNTRY_SOURCE_COVERAGE_CSV),
            "report": str(REPORT_MD),
        },
        "panel_rows": int(len(panel)),
        "iso3_countries": unique_nonmissing(panel["iso3"]),
        "country_years": int(len(country_year)),
        "duplicate_analysis_key_rows": int(
            panel.duplicated(
                ["iso3", "year", "sex_std", "age_std", "cause_std", "measure_std", "metric_std"],
                keep=False,
            ).sum()
        ),
        "duplicate_country_year_source_rows": cy_duplicates,
        "outcome_coverage_rows": int(len(outcome_coverage)),
        "age_sex_coverage_rows": int(len(age_sex_coverage)),
        "year_source_coverage_rows": int(len(year_source_coverage)),
        "country_source_coverage_rows": int(len(country_source_coverage)),
        "notes": [
            "The audit is descriptive and does not define an estimation sample.",
            "Year-level source coverage uses unique ISO3-year rows.",
            "No treatment thresholds, interpolation, or regressions are created here.",
        ],
    }
    SUMMARY_JSON.write_text(json.dumps(summary, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
