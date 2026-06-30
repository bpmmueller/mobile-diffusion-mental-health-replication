"""Merge/audit StatCounter variables into analysis country panels.

Run from the project root:

    python code/python/09_merge_statcounter_analysis_panel.py

This script does not overwrite the main long GBD analysis panel. Instead, it
creates compact country-year and country-biennial sidecar panels containing
ICT/GDP variables, selected StatCounter variables, and explicit merge flags.
Future Stata scripts can merge these sidecars onto only the relevant outcome
subsets, avoiding a redundant gigabyte-scale copy of the long outcome panel.
"""

from __future__ import annotations

import csv
import json
from pathlib import Path
from typing import Dict, Iterable, List

import pandas as pd


PROJECT = Path(__file__).resolve().parents[2]
ANALYSIS = PROJECT / "data" / "analysis"
DERIVED = PROJECT / "data" / "derived"
TABLES = PROJECT / "outputs" / "tables"
LOGS = PROJECT / "outputs" / "logs"

ANALYSIS_PANEL = ANALYSIS / "analysis_panel_long.csv"
SC_YEAR = DERIVED / "statcounter_social_media_country_year.csv"
SC_BIENNIAL = DERIVED / "statcounter_social_media_country_biennial.csv"

OUT_YEAR_CSV = ANALYSIS / "analysis_country_year_statcounter.csv"
OUT_YEAR_DTA = ANALYSIS / "analysis_country_year_statcounter.dta"
OUT_BIENNIAL_CSV = ANALYSIS / "analysis_country_biennial_statcounter.csv"
OUT_BIENNIAL_DTA = ANALYSIS / "analysis_country_biennial_statcounter.dta"

AUDIT_ANNUAL_BY_YEAR = TABLES / "statcounter_merge_audit_annual_by_year.csv"
AUDIT_BIENNIAL_BY_PERIOD = TABLES / "statcounter_merge_audit_biennial_by_period.csv"
AUDIT_MISSING_ANNUAL = TABLES / "statcounter_merge_audit_missing_annual_country_years.csv"
AUDIT_MISSING_BIENNIAL = TABLES / "statcounter_merge_audit_missing_biennial_country_periods.csv"
AUDIT_VARIABLE_COVERAGE = TABLES / "statcounter_merge_audit_variable_coverage.csv"
SUMMARY_JSON = LOGS / "09_merge_statcounter_analysis_panel_summary.json"

BASE_COLS = [
    "iso3",
    "canonical_country",
    "year",
    "has_ict_country",
    "has_gdp_country",
    "country_data_status",
    "ict_country_key",
    "gdp_country_key",
    "fixed_tel_subs_per100",
    "fixed_broadband_subs_per100",
    "mobile_cell_subs_per100",
    "internet_users_pct",
    "ict_year_in_source",
    "gdp_pc_ppp_2021",
    "ln_gdp_pc_ppp_2021",
    "gdp_year_in_source",
]

SC_PLATFORM_COLS = [
    "facebook",
    "youtube",
    "twitter",
    "instagram",
    "pinterest",
    "reddit",
    "top_platform",
    "top_platform_share",
    "platform_hhi",
    "n_platforms_nonmissing",
    "share_sum",
]

SC_META_COLS_YEAR = [
    "year",
    "iso3",
    "statcounter_country_raw",
    "statcounter_country_key",
    "country_match_method",
]

SC_META_COLS_BIENNIAL = [
    "period_start",
    "period_end",
    "iso3",
    "statcounter_country_raw",
    "statcounter_country_key",
    "country_match_method",
    "n_years_contributing",
    "period_complete_2yr",
]

EXPOSURE_COLS = [
    "fixed_tel_subs_per100",
    "fixed_broadband_subs_per100",
    "mobile_cell_subs_per100",
    "internet_users_pct",
    "gdp_pc_ppp_2021",
    "ln_gdp_pc_ppp_2021",
]


def ensure_dirs() -> None:
    for path in [ANALYSIS, TABLES, LOGS]:
        path.mkdir(parents=True, exist_ok=True)


def write_csv(path: Path, df: pd.DataFrame) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    df.to_csv(path, index=False, quoting=csv.QUOTE_MINIMAL)


def try_write_stata(csv_path: Path, dta_path: Path) -> Dict[str, str]:
    try:
        df = pd.read_csv(csv_path)
        df.to_stata(dta_path, write_index=False, version=118)
        return {"status": "success", "path": str(dta_path)}
    except Exception as exc:
        return {"status": "failed", "error": repr(exc)}


def load_country_year_base() -> tuple[pd.DataFrame, Dict[str, object]]:
    panel = pd.read_csv(ANALYSIS_PANEL, usecols=BASE_COLS)
    unique_full = panel.drop_duplicates()
    key_counts = unique_full.groupby(["iso3", "year"]).size().reset_index(name="n_distinct_rows")
    conflicts = key_counts[key_counts["n_distinct_rows"] > 1]

    base = (
        unique_full.sort_values(["iso3", "year"])
        .drop_duplicates(["iso3", "year"], keep="first")
        .reset_index(drop=True)
    )

    summary = {
        "source_rows_read": int(len(panel)),
        "distinct_rows_after_drop_duplicates": int(len(unique_full)),
        "country_year_rows": int(len(base)),
        "countries": int(base["iso3"].nunique()),
        "year_range": [int(base["year"].min()), int(base["year"].max())],
        "country_year_conflicts": int(len(conflicts)),
    }
    return base, summary


def prefix_statcounter(df: pd.DataFrame, time_cols: List[str]) -> pd.DataFrame:
    keep_cols = time_cols + ["iso3"] + [
        col for col in SC_PLATFORM_COLS + ["statcounter_country_raw", "statcounter_country_key", "country_match_method", "n_years_contributing", "period_complete_2yr"]
        if col in df.columns
    ]
    out = df[keep_cols].copy()
    rename = {
        "statcounter_country_raw": "sc_country_raw",
        "statcounter_country_key": "sc_country_key",
        "country_match_method": "sc_match_method",
        "facebook": "sc_facebook",
        "youtube": "sc_youtube",
        "twitter": "sc_twitter",
        "instagram": "sc_instagram",
        "pinterest": "sc_pinterest",
        "reddit": "sc_reddit",
        "top_platform": "sc_top_platform",
        "top_platform_share": "sc_top_share",
        "platform_hhi": "sc_hhi",
        "n_platforms_nonmissing": "sc_n_platforms",
        "share_sum": "sc_share_sum",
        "n_years_contributing": "sc_years_contrib",
        "period_complete_2yr": "sc_period_complete",
    }
    out = out.rename(columns=rename)
    return out


def add_statcounter_flags(df: pd.DataFrame, period_col: str, source_col: str) -> pd.DataFrame:
    out = df.copy()
    out[source_col] = out[source_col].fillna(0).astype(int)
    out["sc_country_in_source"] = out["sc_country_in_source"].fillna(0).astype(int)
    out["sc_core_present"] = (
        (out[source_col] == 1)
        & out["sc_facebook"].notna()
        & out["sc_top_share"].notna()
        & out["sc_hhi"].notna()
    ).astype(int)
    out["sc_fb_ge50"] = ((out["sc_core_present"] == 1) & (out["sc_facebook"] >= 50)).astype(int)
    out["sc_fb_ge75"] = ((out["sc_core_present"] == 1) & (out["sc_facebook"] >= 75)).astype(int)
    out["sc_fb_ge90"] = ((out["sc_core_present"] == 1) & (out["sc_facebook"] >= 90)).astype(int)
    out["sc_facebook_centered"] = out["sc_fb_ge75"]
    out["sc_facebook_relevant"] = out["sc_fb_ge50"]
    out["sc_merge_status"] = "country_absent"
    out.loc[out["sc_country_in_source"] == 1, "sc_merge_status"] = "country_no_period"
    out.loc[out[source_col] == 1, "sc_merge_status"] = "matched_period"

    ordered = [
        col
        for col in [
            "iso3",
            "canonical_country",
            period_col,
            "period_end" if period_col == "period_start" else None,
            "year_min",
            "year_max",
            "n_years_analysis",
            "period_complete_2yr",
        ]
        if col and col in out.columns
    ]
    remaining = [col for col in out.columns if col not in ordered]
    return out[ordered + remaining]


def build_annual(base: pd.DataFrame, sc_year: pd.DataFrame) -> pd.DataFrame:
    sc = prefix_statcounter(sc_year, ["year"])
    source_iso = set(sc["iso3"].dropna().astype(str))
    merged = base.merge(sc, on=["iso3", "year"], how="left", validate="many_to_one")
    merged["sc_year_in_source"] = merged["sc_country_raw"].notna().astype(int)
    merged["sc_country_in_source"] = merged["iso3"].isin(source_iso).astype(int)
    merged = add_statcounter_flags(merged, "year", "sc_year_in_source")
    return merged


def build_biennial(base: pd.DataFrame, sc_biennial: pd.DataFrame) -> pd.DataFrame:
    temp = base.copy()
    temp["period_start"] = 2000 + 2 * ((temp["year"] - 2000) // 2)
    temp["period_end"] = temp["period_start"] + 1

    first_cols = [
        "canonical_country",
        "has_ict_country",
        "has_gdp_country",
        "country_data_status",
        "ict_country_key",
        "gdp_country_key",
    ]
    first = temp.groupby(["iso3", "period_start", "period_end"], dropna=False)[first_cols].first().reset_index()
    counts = temp.groupby(["iso3", "period_start", "period_end"], dropna=False).agg(
        n_years_analysis=("year", "nunique"),
        year_min=("year", "min"),
        year_max=("year", "max"),
        ict_years_in_source=("ict_year_in_source", "sum"),
        gdp_years_in_source=("gdp_year_in_source", "sum"),
    ).reset_index()
    means = temp.groupby(["iso3", "period_start", "period_end"], dropna=False)[EXPOSURE_COLS].mean().reset_index()
    biennial = first.merge(counts, on=["iso3", "period_start", "period_end"], how="left").merge(
        means, on=["iso3", "period_start", "period_end"], how="left"
    )
    biennial["period_complete_2yr"] = (biennial["n_years_analysis"] == 2).astype(int)

    sc = prefix_statcounter(sc_biennial, ["period_start", "period_end"])
    source_iso = set(sc["iso3"].dropna().astype(str))
    merged = biennial.merge(sc, on=["iso3", "period_start", "period_end"], how="left", validate="many_to_one")
    merged["sc_period_in_source"] = merged["sc_country_raw"].notna().astype(int)
    merged["sc_country_in_source"] = merged["iso3"].isin(source_iso).astype(int)
    merged = add_statcounter_flags(merged, "period_start", "sc_period_in_source")
    return merged


def audit_annual(df: pd.DataFrame) -> tuple[pd.DataFrame, pd.DataFrame, pd.DataFrame]:
    by_year = df.groupby("year", dropna=False).agg(
        n_countries=("iso3", "nunique"),
        n_sc_country_in_source=("sc_country_in_source", "sum"),
        n_sc_year_in_source=("sc_year_in_source", "sum"),
        n_sc_core_present=("sc_core_present", "sum"),
        n_sc_fb_ge50=("sc_fb_ge50", "sum"),
        n_sc_fb_ge75=("sc_fb_ge75", "sum"),
        n_sc_fb_ge90=("sc_fb_ge90", "sum"),
        mean_sc_facebook=("sc_facebook", "mean"),
        median_sc_facebook=("sc_facebook", "median"),
        mean_sc_top_share=("sc_top_share", "mean"),
        mean_sc_hhi=("sc_hhi", "mean"),
        mean_mobile=("mobile_cell_subs_per100", "mean"),
        mean_internet=("internet_users_pct", "mean"),
    ).reset_index()
    for col in ["n_sc_year_in_source", "n_sc_core_present", "n_sc_fb_ge50", "n_sc_fb_ge75", "n_sc_fb_ge90"]:
        by_year[f"share_{col[2:]}"] = 100 * by_year[col] / by_year["n_countries"]

    missing = df[(df["year"].between(2009, 2019)) & (df["sc_year_in_source"] == 0)][
        ["iso3", "canonical_country", "year", "sc_country_in_source", "sc_merge_status"]
    ].sort_values(["iso3", "year"])

    variables = []
    for column in ["sc_facebook", "sc_youtube", "sc_twitter", "sc_instagram", "sc_pinterest", "sc_reddit", "sc_top_share", "sc_hhi"]:
        variables.append(
            {
                "dataset": "annual",
                "variable": column,
                "n_nonmissing": int(df[column].notna().sum()),
                "n_country_years": int(len(df)),
                "share_nonmissing": 100 * df[column].notna().mean(),
                "n_nonmissing_2009_2019": int(df[df["year"].between(2009, 2019)][column].notna().sum()),
                "share_nonmissing_2009_2019": 100 * df[df["year"].between(2009, 2019)][column].notna().mean(),
            }
        )
    coverage = pd.DataFrame(variables)
    return by_year, missing, coverage


def audit_biennial(df: pd.DataFrame) -> tuple[pd.DataFrame, pd.DataFrame, pd.DataFrame]:
    by_period = df.groupby(["period_start", "period_end"], dropna=False).agg(
        n_countries=("iso3", "nunique"),
        n_period_complete_2yr=("period_complete_2yr", "sum"),
        n_sc_country_in_source=("sc_country_in_source", "sum"),
        n_sc_period_in_source=("sc_period_in_source", "sum"),
        n_sc_core_present=("sc_core_present", "sum"),
        n_sc_period_complete=("sc_period_complete", "sum"),
        n_sc_fb_ge50=("sc_fb_ge50", "sum"),
        n_sc_fb_ge75=("sc_fb_ge75", "sum"),
        n_sc_fb_ge90=("sc_fb_ge90", "sum"),
        mean_sc_facebook=("sc_facebook", "mean"),
        median_sc_facebook=("sc_facebook", "median"),
        mean_sc_top_share=("sc_top_share", "mean"),
        mean_sc_hhi=("sc_hhi", "mean"),
        mean_mobile=("mobile_cell_subs_per100", "mean"),
        mean_internet=("internet_users_pct", "mean"),
    ).reset_index()
    for col in ["n_sc_period_in_source", "n_sc_core_present", "n_sc_fb_ge50", "n_sc_fb_ge75", "n_sc_fb_ge90"]:
        by_period[f"share_{col[2:]}"] = 100 * by_period[col] / by_period["n_countries"]

    missing = df[(df["period_start"].between(2008, 2018)) & (df["sc_period_in_source"] == 0)][
        ["iso3", "canonical_country", "period_start", "period_end", "sc_country_in_source", "sc_merge_status"]
    ].sort_values(["iso3", "period_start"])

    variables = []
    for column in ["sc_facebook", "sc_youtube", "sc_twitter", "sc_instagram", "sc_pinterest", "sc_reddit", "sc_top_share", "sc_hhi"]:
        in_period = df[df["period_start"].between(2008, 2018)]
        variables.append(
            {
                "dataset": "biennial",
                "variable": column,
                "n_nonmissing": int(df[column].notna().sum()),
                "n_country_periods": int(len(df)),
                "share_nonmissing": 100 * df[column].notna().mean(),
                "n_nonmissing_2008_2019": int(in_period[column].notna().sum()),
                "share_nonmissing_2008_2019": 100 * in_period[column].notna().mean(),
            }
        )
    coverage = pd.DataFrame(variables)
    return by_period, missing, coverage


def main() -> None:
    ensure_dirs()
    base, base_summary = load_country_year_base()
    sc_year = pd.read_csv(SC_YEAR)
    sc_biennial = pd.read_csv(SC_BIENNIAL)

    annual = build_annual(base, sc_year)
    biennial = build_biennial(base, sc_biennial)

    write_csv(OUT_YEAR_CSV, annual)
    write_csv(OUT_BIENNIAL_CSV, biennial)
    dta_status = {
        "annual": try_write_stata(OUT_YEAR_CSV, OUT_YEAR_DTA),
        "biennial": try_write_stata(OUT_BIENNIAL_CSV, OUT_BIENNIAL_DTA),
    }

    annual_audit, annual_missing, annual_coverage = audit_annual(annual)
    biennial_audit, biennial_missing, biennial_coverage = audit_biennial(biennial)
    variable_coverage = pd.concat([annual_coverage, biennial_coverage], ignore_index=True)

    write_csv(AUDIT_ANNUAL_BY_YEAR, annual_audit)
    write_csv(AUDIT_BIENNIAL_BY_PERIOD, biennial_audit)
    write_csv(AUDIT_MISSING_ANNUAL, annual_missing)
    write_csv(AUDIT_MISSING_BIENNIAL, biennial_missing)
    write_csv(AUDIT_VARIABLE_COVERAGE, variable_coverage)

    summary = {
        "script": str(Path(__file__).resolve()),
        "base_summary": base_summary,
        "annual_rows": int(len(annual)),
        "annual_countries": int(annual["iso3"].nunique()),
        "annual_year_range": [int(annual["year"].min()), int(annual["year"].max())],
        "annual_statcounter_rows": int(annual["sc_year_in_source"].sum()),
        "annual_statcounter_countries": int(annual[annual["sc_country_in_source"] == 1]["iso3"].nunique()),
        "annual_missing_2009_2019_rows": int(len(annual_missing)),
        "biennial_rows": int(len(biennial)),
        "biennial_countries": int(biennial["iso3"].nunique()),
        "biennial_period_range": [int(biennial["period_start"].min()), int(biennial["period_start"].max())],
        "biennial_statcounter_rows": int(biennial["sc_period_in_source"].sum()),
        "biennial_statcounter_countries": int(biennial[biennial["sc_country_in_source"] == 1]["iso3"].nunique()),
        "biennial_missing_2008_2019_rows": int(len(biennial_missing)),
        "outputs": {
            "annual_csv": str(OUT_YEAR_CSV),
            "annual_dta": str(OUT_YEAR_DTA),
            "biennial_csv": str(OUT_BIENNIAL_CSV),
            "biennial_dta": str(OUT_BIENNIAL_DTA),
            "annual_audit": str(AUDIT_ANNUAL_BY_YEAR),
            "biennial_audit": str(AUDIT_BIENNIAL_BY_PERIOD),
            "annual_missing": str(AUDIT_MISSING_ANNUAL),
            "biennial_missing": str(AUDIT_MISSING_BIENNIAL),
            "variable_coverage": str(AUDIT_VARIABLE_COVERAGE),
        },
        "dta_status": dta_status,
        "measurement_note": "StatCounter variables are platform shares among social-media referrals/page views, not users or total social-media adoption.",
    }
    SUMMARY_JSON.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
