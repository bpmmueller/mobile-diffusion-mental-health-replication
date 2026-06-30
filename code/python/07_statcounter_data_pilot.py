"""StatCounter social-media data pilot.

Run from the project root with the bundled or system Python:

    python code/python/07_statcounter_data_pilot.py

This script downloads StatCounter country-month social-media market-share
files, reshapes them into long and wide panels, crosswalks country names to
ISO3, and writes first diagnostic tables and SVG figures.

Measurement note: StatCounter social-media stats are platform shares among
social-media referrals/page views in the StatCounter network. They are not
counts of social-media users, time spent, app use, or population exposure.
"""

from __future__ import annotations

import argparse
import csv
import html
import json
import math
import re
import time
import unicodedata
from collections import Counter, defaultdict
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, Iterable, List, Optional, Tuple
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

import pandas as pd


PROJECT = Path(__file__).resolve().parents[2]
RAW = PROJECT / "data" / "raw" / "statcounter"
DERIVED = PROJECT / "data" / "derived"
ANALYSIS = PROJECT / "data" / "analysis"
TABLES = PROJECT / "outputs" / "tables"
FIGURES = PROJECT / "outputs" / "figures"
FIGURE_DATA = FIGURES / "figure_data"
LOGS = PROJECT / "outputs" / "logs"

CROSSWALK_CSV = DERIVED / "country_crosswalk_gbd_ict_gdp.csv"
ANALYSIS_PANEL_CSV = ANALYSIS / "analysis_panel_long.csv"

BASE_URL = "https://gs.statcounter.com/download/social-media-country/?year={year}&month={month}"
USER_AGENT = "Mozilla/5.0 StatCounterDataPilot/1.0"

LONG_CSV = DERIVED / "statcounter_social_media_country_month_platform.csv"
MONTH_CSV = DERIVED / "statcounter_social_media_country_month.csv"
YEAR_CSV = DERIVED / "statcounter_social_media_country_year.csv"
BIENNIAL_CSV = DERIVED / "statcounter_social_media_country_biennial.csv"

LONG_DTA = DERIVED / "statcounter_social_media_country_month_platform.dta"
MONTH_DTA = DERIVED / "statcounter_social_media_country_month.dta"
YEAR_DTA = DERIVED / "statcounter_social_media_country_year.dta"
BIENNIAL_DTA = DERIVED / "statcounter_social_media_country_biennial.dta"

COUNTRY_MATCH_CSV = TABLES / "statcounter_country_match_summary.csv"
PLATFORM_COVERAGE_CSV = TABLES / "statcounter_platform_coverage_by_year.csv"
FOCAL_COUNTRY_CSV = TABLES / "statcounter_focal_country_platform_year.csv"
SUMMARY_JSON = LOGS / "07_statcounter_data_pilot_summary.json"

FIG_PLATFORM_MEAN = FIGURES / "statcounter_01_mean_platform_shares_2009_2019.svg"
FIG_G2012_FACEBOOK = FIGURES / "statcounter_02_g2012_focal_facebook_share.svg"
FIG_CONTEXT_FACEBOOK = FIGURES / "statcounter_03_context_facebook_share.svg"

PLATFORM_ORDER = [
    "facebook",
    "youtube",
    "twitter",
    "instagram",
    "pinterest",
    "reddit",
    "tiktok",
    "stumbleupon",
    "tumblr",
]

PLATFORM_LABELS = {
    "facebook": "Facebook",
    "youtube": "YouTube",
    "twitter": "Twitter/X",
    "instagram": "Instagram",
    "pinterest": "Pinterest",
    "reddit": "Reddit",
    "tiktok": "TikTok",
    "stumbleupon": "StumbleUpon",
    "tumblr": "Tumblr",
}

LONG_COLUMNS = [
    "year",
    "month",
    "platform_raw",
    "platform_key",
    "statcounter_country_raw",
    "statcounter_country_key",
    "iso3",
    "canonical_country",
    "country_match_method",
    "country_matched",
    "in_analysis_panel",
    "share",
]

COLORS = {
    "facebook": "#2F5D8C",
    "youtube": "#B64A4A",
    "twitter": "#2F7F89",
    "instagram": "#7B5F99",
    "pinterest": "#A6782A",
    "reddit": "#6A6A6A",
    "tiktok": "#222222",
    "stumbleupon": "#3E7A58",
    "tumblr": "#8C6A3E",
    "CHN": "#2F5D8C",
    "LSO": "#3E7A58",
    "MLI": "#A6782A",
    "SEN": "#B64A4A",
    "IRN": "#2F5D8C",
    "SDN": "#A6782A",
    "ZWE": "#B64A4A",
    "MMR": "#3E7A58",
}


MANUAL_COUNTRY_OVERRIDES: Dict[str, Tuple[str, str]] = {
    "aland_islands": ("ALA", "Aland Islands"),
    "bonaire_sint_eustatius_and_saba": ("BES", "Bonaire, Sint Eustatius and Saba"),
    "bolivia": ("BOL", "Bolivia"),
    "brunei_darussalam": ("BRN", "Brunei"),
    "cape_verde": ("CPV", "Cape Verde"),
    "congo": ("COG", "Congo"),
    "congo_the_democratic_republic_of": ("COD", "Democratic Republic of the Congo"),
    "cote_d_ivoire": ("CIV", "Cote d'Ivoire"),
    "curacao": ("CUW", "Curacao"),
    "falkland_islands_malvinas": ("FLK", "Falkland Islands"),
    "faroe_islands": ("FRO", "Faroe Islands"),
    "holy_see_vatican_city_state": ("VAT", "Vatican City"),
    "iran_islamic_republic_of": ("IRN", "Iran"),
    "korea_democratic_people_s_republic_of": ("PRK", "North Korea"),
    "korea_democratic_peoples_republic_of": ("PRK", "North Korea"),
    "korea_republic_of": ("KOR", "South Korea"),
    "lao_people_s_democratic_republic": ("LAO", "Laos"),
    "lao_peoples_democratic_republic": ("LAO", "Laos"),
    "macedonia": ("MKD", "North Macedonia"),
    "macao": ("MAC", "Macao"),
    "micronesia_federated_states_of": ("FSM", "Micronesia"),
    "moldova_republic_of": ("MDA", "Moldova"),
    "palestinian_territory": ("PSE", "Palestine"),
    "reunion": ("REU", "Reunion"),
    "russian_federation": ("RUS", "Russia"),
    "saint_helena": ("SHN", "Saint Helena"),
    "saint_martin_collectivity_of": ("MAF", "Saint Martin"),
    "sint_maarten": ("SXM", "Sint Maarten"),
    "swaziland": ("SWZ", "Eswatini"),
    "syrian_arab_republic": ("SYR", "Syria"),
    "tanzania_united_republic_of": ("TZA", "Tanzania"),
    "timor_leste": ("TLS", "East Timor"),
    "venezuela": ("VEN", "Venezuela"),
    "virgin_island_u_s": ("VIR", "United States Virgin Islands"),
    "virgin_islands_british": ("VGB", "British Virgin Islands"),
}


@dataclass(frozen=True)
class CountryMatch:
    iso3: str
    canonical_country: str
    match_method: str


def ensure_dirs() -> None:
    for path in [RAW, DERIVED, TABLES, FIGURES, FIGURE_DATA, LOGS]:
        path.mkdir(parents=True, exist_ok=True)


def repair_text(value: object) -> str:
    if value is None:
        return ""
    return re.sub(r"\s+", " ", str(value).strip())


def country_key(value: object) -> str:
    text = repair_text(value).lower()
    text = unicodedata.normalize("NFKD", text)
    text = "".join(ch for ch in text if not unicodedata.combining(ch))
    text = text.replace("&", " and ")
    text = re.sub(r"[^a-z0-9]+", "_", text)
    return re.sub(r"_+", "_", text).strip("_")


def platform_key(value: object) -> str:
    key = country_key(value)
    replacements = {
        "twitter": "twitter",
        "x_twitter": "twitter",
        "twitter_x": "twitter",
        "reddit": "reddit",
        "stumbleupon": "stumbleupon",
        "you_tube": "youtube",
    }
    key = replacements.get(key, key)
    if not key:
        key = "unknown"
    if key[0].isdigit():
        key = f"p_{key}"
    return key[:30]


def load_analysis_iso3() -> set[str]:
    panel = pd.read_csv(ANALYSIS_PANEL_CSV, usecols=["iso3"])
    return set(panel["iso3"].dropna().astype(str).str.upper().unique())


def build_country_map() -> Tuple[Dict[str, CountryMatch], Dict[str, List[str]]]:
    crosswalk = pd.read_csv(CROSSWALK_CSV)
    candidates: Dict[str, List[CountryMatch]] = defaultdict(list)
    source_columns = [
        "canonical_country",
        "ict_country_raw",
        "gdp_country_raw",
        "manual_country_name",
    ]

    for _, row in crosswalk.iterrows():
        iso3 = repair_text(row.get("iso3")).upper()
        canonical = repair_text(row.get("canonical_country"))
        if not iso3 or len(iso3) != 3:
            continue
        for column in source_columns:
            value = repair_text(row.get(column))
            if value and value.lower() != "nan":
                candidates[country_key(value)].append(CountryMatch(iso3, canonical, f"crosswalk_{column}"))

    country_map: Dict[str, CountryMatch] = {}
    ambiguous: Dict[str, List[str]] = {}
    for key, matches in candidates.items():
        unique = {(m.iso3, m.canonical_country) for m in matches}
        if len(unique) == 1:
            country_map[key] = matches[0]
        else:
            ambiguous[key] = sorted([f"{iso}:{country}" for iso, country in unique])

    for key, (iso3, canonical) in MANUAL_COUNTRY_OVERRIDES.items():
        country_map[key] = CountryMatch(iso3, canonical, "manual_override")
        ambiguous.pop(key, None)

    return country_map, ambiguous


def statcounter_raw_path(year: int, month: int) -> Path:
    return RAW / f"statcounter_social_media_country_{year}_{month:02d}.csv"


def download_one(year: int, month: int, refresh: bool = False, retries: int = 3) -> Dict[str, object]:
    path = statcounter_raw_path(year, month)
    if path.exists() and not refresh:
        return {"year": year, "month": month, "status": "cached", "path": str(path), "bytes": path.stat().st_size}

    url = BASE_URL.format(year=year, month=month)
    last_error = ""
    for attempt in range(1, retries + 1):
        try:
            request = Request(url, headers={"User-Agent": USER_AGENT})
            with urlopen(request, timeout=40) as response:
                content = response.read()
            path.write_bytes(content)
            return {"year": year, "month": month, "status": "downloaded", "path": str(path), "bytes": len(content)}
        except (HTTPError, URLError, TimeoutError, OSError) as exc:
            last_error = repr(exc)
            time.sleep(min(2 * attempt, 6))

    return {"year": year, "month": month, "status": "failed", "path": str(path), "error": last_error}


def download_months(start_year: int, end_year: int, refresh: bool = False) -> List[Dict[str, object]]:
    statuses = []
    for year in range(start_year, end_year + 1):
        for month in range(1, 13):
            status = download_one(year, month, refresh=refresh)
            statuses.append(status)
            print(f"{year}-{month:02d}: {status['status']}", flush=True)
            time.sleep(0.05)
    return statuses


def read_month(year: int, month: int, country_map: Dict[str, CountryMatch], analysis_iso3: set[str]) -> pd.DataFrame:
    path = statcounter_raw_path(year, month)
    if not path.exists() or path.stat().st_size == 0:
        raise FileNotFoundError(path)

    wide = pd.read_csv(path, encoding="utf-8-sig")
    if wide.empty:
        return pd.DataFrame(columns=LONG_COLUMNS)

    platform_col = wide.columns[0]
    long = wide.melt(id_vars=[platform_col], var_name="statcounter_country_raw", value_name="share")
    long = long.rename(columns={platform_col: "platform_raw"})
    long["year"] = year
    long["month"] = month
    long["platform_raw"] = long["platform_raw"].map(repair_text)
    long["platform_key"] = long["platform_raw"].map(platform_key)
    long["statcounter_country_raw"] = long["statcounter_country_raw"].map(repair_text)
    long["statcounter_country_key"] = long["statcounter_country_raw"].map(country_key)
    long["share"] = pd.to_numeric(long["share"], errors="coerce")

    matches = long["statcounter_country_key"].map(country_map)
    long["iso3"] = matches.map(lambda m: m.iso3 if isinstance(m, CountryMatch) else "")
    long["canonical_country"] = matches.map(lambda m: m.canonical_country if isinstance(m, CountryMatch) else "")
    long["country_match_method"] = matches.map(lambda m: m.match_method if isinstance(m, CountryMatch) else "unmatched")
    long["country_matched"] = (long["iso3"] != "").astype(int)
    long["in_analysis_panel"] = long["iso3"].isin(analysis_iso3).astype(int)

    return long[LONG_COLUMNS]


def reshape_all(start_year: int, end_year: int, country_map: Dict[str, CountryMatch], analysis_iso3: set[str]) -> pd.DataFrame:
    frames = []
    failed = []
    for year in range(start_year, end_year + 1):
        for month in range(1, 13):
            try:
                month_df = read_month(year, month, country_map, analysis_iso3)
                if not month_df.empty:
                    frames.append(month_df)
            except Exception as exc:
                failed.append({"year": year, "month": month, "error": repr(exc)})
    if failed:
        raise RuntimeError(f"Failed to read {len(failed)} monthly files: {failed[:5]}")
    if not frames:
        raise RuntimeError("No StatCounter monthly files contained platform rows.")
    return pd.concat(frames, ignore_index=True)


def build_wide(long: pd.DataFrame, time_cols: List[str]) -> pd.DataFrame:
    id_cols = time_cols + [
        "iso3",
        "canonical_country",
        "statcounter_country_raw",
        "statcounter_country_key",
        "country_match_method",
        "country_matched",
        "in_analysis_panel",
    ]
    matched = long[long["country_matched"] == 1].copy()
    platform_avg = (
        matched.groupby(id_cols + ["platform_key"], dropna=False)["share"]
        .mean()
        .reset_index()
    )
    wide = (
        platform_avg.pivot_table(index=id_cols, columns="platform_key", values="share", aggfunc="mean")
        .reset_index()
    )
    wide.columns.name = None

    top = (
        platform_avg.dropna(subset=["share"])
        .sort_values(id_cols + ["share"], ascending=[True] * len(id_cols) + [False])
        .groupby(id_cols, dropna=False)
        .head(1)
        .rename(columns={"platform_key": "top_platform", "share": "top_platform_share"})
    )
    top = top[id_cols + ["top_platform", "top_platform_share"]]

    hhi = platform_avg.dropna(subset=["share"]).copy()
    hhi["share_sq"] = (hhi["share"] / 100) ** 2
    hhi = hhi.groupby(id_cols, dropna=False).agg(
        platform_hhi=("share_sq", "sum"),
        n_platforms_nonmissing=("share", "count"),
        share_sum=("share", "sum"),
    ).reset_index()

    output = wide.merge(top, on=id_cols, how="left").merge(hhi, on=id_cols, how="left")
    return output


def build_year_panel(long: pd.DataFrame) -> Tuple[pd.DataFrame, pd.DataFrame]:
    time_cols = ["year"]
    annual_long = (
        long.groupby(
            time_cols
            + [
                "platform_raw",
                "platform_key",
                "statcounter_country_raw",
                "statcounter_country_key",
                "iso3",
                "canonical_country",
                "country_match_method",
                "country_matched",
                "in_analysis_panel",
            ],
            dropna=False,
        )["share"]
        .mean()
        .reset_index()
    )
    annual_wide = build_wide(annual_long, ["year"])
    return annual_long, annual_wide


def build_biennial_panel(annual_long: pd.DataFrame) -> pd.DataFrame:
    annual_long = annual_long.copy()
    annual_long["period_start"] = 2000 + 2 * ((annual_long["year"] - 2000) // 2)
    annual_long["period_end"] = annual_long["period_start"] + 1
    biennial_long = (
        annual_long.groupby(
            [
                "period_start",
                "period_end",
                "platform_raw",
                "platform_key",
                "statcounter_country_raw",
                "statcounter_country_key",
                "iso3",
                "canonical_country",
                "country_match_method",
                "country_matched",
                "in_analysis_panel",
            ],
            dropna=False,
        )
        .agg(share=("share", "mean"), n_years_contributing=("year", "nunique"))
        .reset_index()
    )
    biennial_wide = build_wide(biennial_long, ["period_start", "period_end"])
    n_years = (
        biennial_long.groupby(
            [
                "period_start",
                "period_end",
                "iso3",
                "canonical_country",
                "statcounter_country_raw",
                "statcounter_country_key",
                "country_match_method",
                "country_matched",
                "in_analysis_panel",
            ],
            dropna=False,
        )["n_years_contributing"]
        .max()
        .reset_index()
    )
    biennial_wide = biennial_wide.merge(
        n_years,
        on=[
            "period_start",
            "period_end",
            "iso3",
            "canonical_country",
            "statcounter_country_raw",
            "statcounter_country_key",
            "country_match_method",
            "country_matched",
            "in_analysis_panel",
        ],
        how="left",
    )
    biennial_wide["period_complete_2yr"] = (biennial_wide["n_years_contributing"] == 2).astype(int)
    return biennial_wide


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


def country_match_summary(long: pd.DataFrame) -> pd.DataFrame:
    long = long.copy()
    long["year_month"] = long["year"] * 100 + long["month"]
    rows = (
        long.groupby(
            [
                "statcounter_country_raw",
                "statcounter_country_key",
                "iso3",
                "canonical_country",
                "country_match_method",
                "country_matched",
                "in_analysis_panel",
            ],
            dropna=False,
        )
        .agg(
            n_years=("year", "nunique"),
            n_month_numbers=("month", "nunique"),
            n_year_months=("year_month", "nunique"),
            n_platform_observations=("share", "count"),
        )
        .reset_index()
        .sort_values(["country_matched", "in_analysis_panel", "statcounter_country_raw"], ascending=[True, False, True])
    )
    return rows


def platform_coverage_by_year(long: pd.DataFrame) -> pd.DataFrame:
    matched = long[(long["country_matched"] == 1) & (long["in_analysis_panel"] == 1)].copy()
    return (
        matched.groupby(["year", "platform_key", "platform_raw"], dropna=False)
        .agg(
            n_country_months=("share", "count"),
            n_countries=("iso3", "nunique"),
            mean_share=("share", "mean"),
            median_share=("share", "median"),
            max_share=("share", "max"),
        )
        .reset_index()
        .sort_values(["year", "mean_share"], ascending=[True, False])
    )


def focal_country_year_table(year_wide: pd.DataFrame) -> pd.DataFrame:
    focal_iso = ["CHN", "LSO", "MLI", "SEN", "IRN", "SDN", "ZWE", "MMR", "USA", "BRA"]
    keep_cols = [
        "year",
        "iso3",
        "canonical_country",
        "facebook",
        "youtube",
        "twitter",
        "instagram",
        "pinterest",
        "reddit",
        "top_platform",
        "top_platform_share",
        "platform_hhi",
        "share_sum",
    ]
    available = [col for col in keep_cols if col in year_wide.columns]
    table = year_wide[year_wide["iso3"].isin(focal_iso)][available].copy()
    return table.sort_values(["iso3", "year"])


def fmt(value: object, digits: int = 1) -> str:
    if value is None or pd.isna(value):
        return ""
    value = float(value)
    if abs(value - round(value)) < 10 ** (-(digits + 1)):
        return str(int(round(value)))
    return f"{value:.{digits}f}".rstrip("0").rstrip(".")


def esc(value: object) -> str:
    return html.escape(str(value), quote=True)


def draw_line_chart(
    path: Path,
    data: pd.DataFrame,
    series: List[dict],
    title: str,
    subtitle: str,
    source_note: str,
    y_label: str = "Share of social-media referrals (%)",
    width: int = 1120,
    height: int = 700,
) -> None:
    data = data.copy()
    x_min = int(data["year"].min())
    x_max = int(data["year"].max())
    y_min = 0.0
    y_max = 100.0

    margin_left = 86
    margin_right = 46
    margin_top = 112
    margin_bottom = 84
    plot_w = width - margin_left - margin_right
    plot_h = height - margin_top - margin_bottom

    def x_map(year: float) -> float:
        return margin_left + (float(year) - x_min) / (x_max - x_min) * plot_w

    def y_map(value: float) -> float:
        return margin_top + (y_max - float(value)) / (y_max - y_min) * plot_h

    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
        '<rect width="100%" height="100%" fill="#FFFFFF"/>',
        f'<text x="{margin_left}" y="46" font-family="Arial, sans-serif" font-size="26" font-weight="700" fill="#222222">{esc(title)}</text>',
        f'<text x="{margin_left}" y="76" font-family="Arial, sans-serif" font-size="15" fill="#555555">{esc(subtitle)}</text>',
    ]

    for tick in range(0, 101, 20):
        y = y_map(tick)
        parts.append(f'<line x1="{margin_left}" y1="{y:.2f}" x2="{width - margin_right}" y2="{y:.2f}" stroke="#E6E6E6" stroke-width="1"/>')
        parts.append(f'<text x="{margin_left - 12}" y="{y + 5:.2f}" text-anchor="end" font-family="Arial, sans-serif" font-size="13" fill="#555555">{tick}</text>')

    for year in range(x_min, x_max + 1):
        if year == x_min or year == x_max or year % 2 == 0:
            x = x_map(year)
            parts.append(f'<line x1="{x:.2f}" y1="{margin_top}" x2="{x:.2f}" y2="{height - margin_bottom}" stroke="#F2F2F2" stroke-width="1"/>')
            parts.append(f'<text x="{x:.2f}" y="{height - margin_bottom + 28}" text-anchor="middle" font-family="Arial, sans-serif" font-size="13" fill="#555555">{year}</text>')

    parts.append(f'<line x1="{margin_left}" y1="{height - margin_bottom}" x2="{width - margin_right}" y2="{height - margin_bottom}" stroke="#333333" stroke-width="1.4"/>')
    parts.append(f'<line x1="{margin_left}" y1="{margin_top}" x2="{margin_left}" y2="{height - margin_bottom}" stroke="#333333" stroke-width="1.4"/>')
    parts.append(f'<text x="{width / 2:.2f}" y="{height - 22}" text-anchor="middle" font-family="Arial, sans-serif" font-size="14" fill="#333333">Year</text>')
    parts.append(f'<text transform="translate(24,{margin_top + plot_h / 2:.2f}) rotate(-90)" text-anchor="middle" font-family="Arial, sans-serif" font-size="14" fill="#333333">{esc(y_label)}</text>')

    for spec in series:
        col = spec["column"]
        clean = data[["year", col]].dropna().sort_values("year")
        if clean.empty:
            continue
        points = " ".join(f"{x_map(row.year):.2f},{y_map(getattr(row, col)):.2f}" for row in clean.itertuples())
        dash = f' stroke-dasharray="{spec["dash"]}"' if spec.get("dash") else ""
        parts.append(f'<polyline points="{points}" fill="none" stroke="{spec["color"]}" stroke-width="{spec.get("width", 3)}" stroke-linejoin="round" stroke-linecap="round"{dash}/>')

    legend_x = margin_left + 18
    legend_y = margin_top - 18
    legend_step = 112
    for i, spec in enumerate(series):
        x = legend_x + (i % 5) * legend_step
        y = legend_y + (i // 5) * 22
        dash = f' stroke-dasharray="{spec["dash"]}"' if spec.get("dash") else ""
        parts.append(f'<line x1="{x}" y1="{y}" x2="{x + 30}" y2="{y}" stroke="{spec["color"]}" stroke-width="3" stroke-linecap="round"{dash}/>')
        parts.append(f'<text x="{x + 38}" y="{y + 5}" font-family="Arial, sans-serif" font-size="12" fill="#333333">{esc(spec["label"])}</text>')

    parts.append(f'<text x="{width - margin_right}" y="{height - 20}" text-anchor="end" font-family="Arial, sans-serif" font-size="11" fill="#777777">{esc(source_note)}</text>')
    parts.append("</svg>")
    path.write_text("\n".join(parts), encoding="utf-8")


def make_figures(year_wide: pd.DataFrame, start_year: int, end_year: int) -> List[str]:
    figure_paths = []
    analysis = year_wide[(year_wide["in_analysis_panel"] == 1) & (year_wide["year"].between(start_year, end_year))].copy()
    platform_cols = [col for col in PLATFORM_ORDER if col in analysis.columns]

    mean_platforms = analysis.groupby("year")[platform_cols].mean().reset_index()
    write_csv(FIGURE_DATA / "statcounter_01_mean_platform_shares_2009_2019.csv", mean_platforms)
    series = [
        {"column": col, "label": PLATFORM_LABELS.get(col, col), "color": COLORS.get(col, "#666666")}
        for col in ["facebook", "youtube", "twitter", "instagram", "pinterest", "reddit"]
        if col in mean_platforms.columns
    ]
    draw_line_chart(
        FIG_PLATFORM_MEAN,
        mean_platforms,
        series,
        "StatCounter platform shares, country average",
        "Unweighted average across matched countries in the analysis panel",
        "Source: StatCounter Global Stats. Referral/page-view shares; descriptive pilot.",
    )
    figure_paths.append(str(FIG_PLATFORM_MEAN))

    focal_g2012 = year_wide[year_wide["iso3"].isin(["CHN", "LSO", "MLI", "SEN"])].copy()
    focal_g2012 = focal_g2012[["year", "iso3", "canonical_country", "facebook"]].dropna(subset=["facebook"])
    g2012_wide = focal_g2012.pivot_table(index="year", columns="iso3", values="facebook", aggfunc="mean").reset_index()
    write_csv(FIGURE_DATA / "statcounter_02_g2012_focal_facebook_share.csv", focal_g2012)
    series = [
        {"column": iso, "label": iso, "color": COLORS.get(iso, "#666666")}
        for iso in ["CHN", "LSO", "MLI", "SEN"]
        if iso in g2012_wide.columns
    ]
    draw_line_chart(
        FIG_G2012_FACEBOOK,
        g2012_wide,
        series,
        "Facebook share in focal G2012 countries",
        "Countries relevant to the mobile threshold-75 female-depression influence checks",
        "Source: StatCounter Global Stats. Referral/page-view shares; descriptive pilot.",
    )
    figure_paths.append(str(FIG_G2012_FACEBOOK))

    context = year_wide[year_wide["iso3"].isin(["IRN", "SDN", "ZWE", "MMR"])].copy()
    context = context[["year", "iso3", "canonical_country", "facebook"]].dropna(subset=["facebook"])
    context_wide = context.pivot_table(index="year", columns="iso3", values="facebook", aggfunc="mean").reset_index()
    write_csv(FIGURE_DATA / "statcounter_03_context_facebook_share.csv", context)
    series = [
        {"column": iso, "label": iso, "color": COLORS.get(iso, "#666666")}
        for iso in ["IRN", "SDN", "ZWE", "MMR"]
        if iso in context_wide.columns
    ]
    draw_line_chart(
        FIG_CONTEXT_FACEBOOK,
        context_wide,
        series,
        "Facebook share in context-risk countries",
        "Iran, Sudan, Zimbabwe, and Myanmar",
        "Source: StatCounter Global Stats. Referral/page-view shares; descriptive pilot.",
    )
    figure_paths.append(str(FIG_CONTEXT_FACEBOOK))

    return figure_paths


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--start-year", type=int, default=2009)
    parser.add_argument("--end-year", type=int, default=2019)
    parser.add_argument("--refresh", action="store_true", help="Redownload raw monthly files even if cached.")
    parser.add_argument("--skip-download", action="store_true", help="Use existing raw files only.")
    args = parser.parse_args()

    ensure_dirs()
    country_map, ambiguous = build_country_map()
    analysis_iso3 = load_analysis_iso3()

    if args.skip_download:
        download_statuses = []
    else:
        download_statuses = download_months(args.start_year, args.end_year, refresh=args.refresh)
        failed = [s for s in download_statuses if s["status"] == "failed"]
        if failed:
            raise RuntimeError(f"StatCounter downloads failed for {len(failed)} months. First failure: {failed[0]}")

    long = reshape_all(args.start_year, args.end_year, country_map, analysis_iso3)
    month_wide = build_wide(long, ["year", "month"])
    annual_long, year_wide = build_year_panel(long)
    biennial_wide = build_biennial_panel(annual_long)

    write_csv(LONG_CSV, long)
    write_csv(MONTH_CSV, month_wide)
    write_csv(YEAR_CSV, year_wide)
    write_csv(BIENNIAL_CSV, biennial_wide)

    dta_status = {
        "long": try_write_stata(LONG_CSV, LONG_DTA),
        "month": try_write_stata(MONTH_CSV, MONTH_DTA),
        "year": try_write_stata(YEAR_CSV, YEAR_DTA),
        "biennial": try_write_stata(BIENNIAL_CSV, BIENNIAL_DTA),
    }

    match_summary = country_match_summary(long)
    platform_coverage = platform_coverage_by_year(long)
    focal_table = focal_country_year_table(year_wide)
    write_csv(COUNTRY_MATCH_CSV, match_summary)
    write_csv(PLATFORM_COVERAGE_CSV, platform_coverage)
    write_csv(FOCAL_COUNTRY_CSV, focal_table)

    figure_paths = make_figures(year_wide, args.start_year, args.end_year)

    matched_countries = match_summary[match_summary["country_matched"] == 1]["statcounter_country_raw"].nunique()
    analysis_countries = match_summary[match_summary["in_analysis_panel"] == 1]["iso3"].nunique()
    unmatched_countries = match_summary[match_summary["country_matched"] == 0]["statcounter_country_raw"].nunique()
    platform_counts = long.groupby("platform_key")["share"].count().sort_values(ascending=False).head(20).to_dict()

    summary = {
        "script": str(Path(__file__).resolve()),
        "date_range": [args.start_year, args.end_year],
        "raw_dir": str(RAW),
        "n_month_files_expected": (args.end_year - args.start_year + 1) * 12,
        "download_status_counts": dict(Counter(s["status"] for s in download_statuses)) if download_statuses else "skipped",
        "long_rows": int(len(long)),
        "month_rows": int(len(month_wide)),
        "year_rows": int(len(year_wide)),
        "biennial_rows": int(len(biennial_wide)),
        "statcounter_countries_total": int(match_summary["statcounter_country_raw"].nunique()),
        "statcounter_countries_matched": int(matched_countries),
        "statcounter_countries_in_analysis_panel": int(analysis_countries),
        "statcounter_countries_unmatched": int(unmatched_countries),
        "ambiguous_crosswalk_keys": ambiguous,
        "top_platform_observation_counts": platform_counts,
        "outputs": {
            "long_csv": str(LONG_CSV),
            "month_csv": str(MONTH_CSV),
            "year_csv": str(YEAR_CSV),
            "biennial_csv": str(BIENNIAL_CSV),
            "country_match_csv": str(COUNTRY_MATCH_CSV),
            "platform_coverage_csv": str(PLATFORM_COVERAGE_CSV),
            "focal_country_csv": str(FOCAL_COUNTRY_CSV),
            "figures": figure_paths,
        },
        "dta_status": dta_status,
        "measurement_note": "StatCounter social-media data are platform shares among social-media referrals/page views, not users or total social-media adoption.",
    }
    SUMMARY_JSON.write_text(json.dumps(summary, indent=2), encoding="utf-8")

    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
