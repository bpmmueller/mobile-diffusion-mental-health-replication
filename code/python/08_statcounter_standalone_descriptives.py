"""Standalone descriptive audit for StatCounter social-media data.

Run from the project root:

    python code/python/08_statcounter_standalone_descriptives.py

This script reads the cleaned StatCounter annual panel created by
07_statcounter_data_pilot.py and writes tables/figures that describe the
platform environment on its own, before using it in any regressions.
"""

from __future__ import annotations

import csv
import html
import json
import math
from collections import Counter
from pathlib import Path
from typing import Iterable, List

import pandas as pd


PROJECT = Path(__file__).resolve().parents[2]
DERIVED = PROJECT / "data" / "derived"
TABLES = PROJECT / "outputs" / "tables"
FIGURES = PROJECT / "outputs" / "figures"
FIGURE_DATA = FIGURES / "figure_data"
LOGS = PROJECT / "outputs" / "logs"

YEAR_CSV = DERIVED / "statcounter_social_media_country_year.csv"

YEAR_SUMMARY_CSV = TABLES / "statcounter_desc_platform_means_by_year.csv"
TOP_PLATFORM_CSV = TABLES / "statcounter_desc_top_platform_distribution.csv"
COUNTRY_CLASS_CSV = TABLES / "statcounter_desc_country_classification_2010_2016.csv"
FIRST_YEAR_CSV = TABLES / "statcounter_desc_facebook_dominance_first_year.csv"
FIRST_YEAR_SUMMARY_CSV = TABLES / "statcounter_desc_facebook_dominance_first_year_summary.csv"
PERIOD_SUMMARY_CSV = TABLES / "statcounter_desc_period_summary.csv"
FOCAL_SUMMARY_CSV = TABLES / "statcounter_desc_focal_country_summary.csv"

FIG_DOMINANCE = FIGURES / "statcounter_04_facebook_dominance_country_share.svg"
FIG_TOP_PLATFORM = FIGURES / "statcounter_05_top_platform_distribution.svg"
FIG_CONCENTRATION = FIGURES / "statcounter_06_platform_concentration.svg"

SUMMARY_JSON = LOGS / "08_statcounter_standalone_descriptives_summary.json"

PLATFORM_LABELS = {
    "facebook": "Facebook",
    "youtube": "YouTube",
    "twitter": "Twitter/X",
    "instagram": "Instagram",
    "pinterest": "Pinterest",
    "reddit": "Reddit",
    "stumbleupon": "StumbleUpon",
    "orkut": "Orkut",
    "tumblr": "Tumblr",
    "youku": "Youku",
    "renren": "Renren",
    "vkontakte": "VKontakte",
    "sina_weibo": "Sina Weibo",
}

COLORS = {
    "facebook": "#2F5D8C",
    "twitter": "#2F7F89",
    "youtube": "#B64A4A",
    "orkut": "#A6782A",
    "stumbleupon": "#3E7A58",
    "pinterest": "#7B5F99",
    "other": "#7A7A7A",
    "fb_ge50": "#2F5D8C",
    "fb_ge75": "#3E7A58",
    "fb_ge90": "#B64A4A",
    "top_platform_share_mean": "#2F5D8C",
    "top_platform_share_median": "#2F7F89",
    "platform_hhi_mean_pct": "#A6782A",
    "platform_hhi_median_pct": "#B64A4A",
}

FOCAL_COUNTRIES = {
    "CHN": "G2012 influence country",
    "LSO": "G2012 strict-support country",
    "MLI": "G2012 strict-support country",
    "SEN": "G2012 strict-support country",
    "IRN": "context-risk country",
    "SDN": "context-risk country",
    "ZWE": "context-risk country",
    "MMR": "Myanmar context country",
    "USA": "reference country",
    "BRA": "reference country",
}


def ensure_dirs() -> None:
    for path in [TABLES, FIGURES, FIGURE_DATA, LOGS]:
        path.mkdir(parents=True, exist_ok=True)


def write_csv(path: Path, df: pd.DataFrame) -> None:
    df.to_csv(path, index=False, quoting=csv.QUOTE_MINIMAL)


def esc(value: object) -> str:
    return html.escape(str(value), quote=True)


def fmt(value: object, digits: int = 1) -> str:
    if value is None or pd.isna(value):
        return ""
    value = float(value)
    if abs(value - round(value)) < 10 ** (-(digits + 1)):
        return str(int(round(value)))
    return f"{value:.{digits}f}".rstrip("0").rstrip(".")


def draw_line_chart(
    path: Path,
    data: pd.DataFrame,
    series: List[dict],
    title: str,
    subtitle: str,
    y_label: str,
    source_note: str,
    y_min: float = 0,
    y_max: float = 100,
    width: int = 1120,
    height: int = 700,
) -> None:
    x_min = int(data["year"].min())
    x_max = int(data["year"].max())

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

    for tick in range(int(y_min), int(y_max) + 1, 20):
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
        clean = data[["year", spec["column"]]].dropna().sort_values("year")
        if clean.empty:
            continue
        points = " ".join(f"{x_map(row.year):.2f},{y_map(getattr(row, spec['column'])):.2f}" for row in clean.itertuples())
        dash = f' stroke-dasharray="{spec["dash"]}"' if spec.get("dash") else ""
        parts.append(f'<polyline points="{points}" fill="none" stroke="{spec["color"]}" stroke-width="{spec.get("width", 3)}" stroke-linejoin="round" stroke-linecap="round"{dash}/>')

    legend_x = margin_left + 18
    legend_y = margin_top - 18
    legend_step = 150
    for i, spec in enumerate(series):
        x = legend_x + (i % 4) * legend_step
        y = legend_y + (i // 4) * 22
        dash = f' stroke-dasharray="{spec["dash"]}"' if spec.get("dash") else ""
        parts.append(f'<line x1="{x}" y1="{y}" x2="{x + 30}" y2="{y}" stroke="{spec["color"]}" stroke-width="3" stroke-linecap="round"{dash}/>')
        parts.append(f'<text x="{x + 38}" y="{y + 5}" font-family="Arial, sans-serif" font-size="12" fill="#333333">{esc(spec["label"])}</text>')

    parts.append(f'<text x="{width - margin_right}" y="{height - 20}" text-anchor="end" font-family="Arial, sans-serif" font-size="11" fill="#777777">{esc(source_note)}</text>')
    parts.append("</svg>")
    path.write_text("\n".join(parts), encoding="utf-8")


def load_panel() -> pd.DataFrame:
    df = pd.read_csv(YEAR_CSV)
    df = df[df["in_analysis_panel"] == 1].copy()
    for col in ["facebook", "top_platform_share", "platform_hhi", "share_sum"]:
        if col in df.columns:
            df[col] = pd.to_numeric(df[col], errors="coerce")
    return df


def by_year_summary(df: pd.DataFrame) -> pd.DataFrame:
    rows = []
    for year, group in df.groupby("year"):
        facebook = group["facebook"].dropna()
        rows.append(
            {
                "year": int(year),
                "n_countries": int(group["iso3"].nunique()),
                "facebook_mean": facebook.mean(),
                "facebook_median": facebook.median(),
                "facebook_p25": facebook.quantile(0.25),
                "facebook_p75": facebook.quantile(0.75),
                "facebook_min": facebook.min(),
                "facebook_max": facebook.max(),
                "fb_ge50_count": int((group["facebook"] >= 50).sum()),
                "fb_ge75_count": int((group["facebook"] >= 75).sum()),
                "fb_ge90_count": int((group["facebook"] >= 90).sum()),
                "fb_ge50_share": 100 * (group["facebook"] >= 50).mean(),
                "fb_ge75_share": 100 * (group["facebook"] >= 75).mean(),
                "fb_ge90_share": 100 * (group["facebook"] >= 90).mean(),
                "top_platform_share_mean": group["top_platform_share"].mean(),
                "top_platform_share_median": group["top_platform_share"].median(),
                "platform_hhi_mean": group["platform_hhi"].mean(),
                "platform_hhi_median": group["platform_hhi"].median(),
                "share_sum_mean": group["share_sum"].mean(),
            }
        )
    return pd.DataFrame(rows).sort_values("year")


def top_platform_distribution(df: pd.DataFrame) -> pd.DataFrame:
    counts = (
        df.groupby(["year", "top_platform"], dropna=False)["iso3"]
        .nunique()
        .reset_index(name="n_countries")
    )
    totals = df.groupby("year")["iso3"].nunique().reset_index(name="n_year_countries")
    counts = counts.merge(totals, on="year", how="left")
    counts["share_countries"] = 100 * counts["n_countries"] / counts["n_year_countries"]
    counts = counts.sort_values(["year", "n_countries"], ascending=[True, False])
    return counts


def top_platform_plot_data(distribution: pd.DataFrame) -> pd.DataFrame:
    leading = ["facebook", "twitter", "youtube", "orkut", "stumbleupon", "pinterest"]
    pieces = []
    for platform in leading:
        piece = distribution[distribution["top_platform"] == platform][["year", "share_countries"]].copy()
        piece = piece.rename(columns={"share_countries": platform})
        pieces.append(piece)
    plot = pieces[0]
    for piece in pieces[1:]:
        plot = plot.merge(piece, on="year", how="outer")
    plot = plot.sort_values("year")
    leading_cols = [c for c in leading if c in plot.columns]
    top_all = distribution.groupby("year")["share_countries"].sum().reset_index(name="total")
    plot = plot.merge(top_all, on="year", how="left")
    plot["other"] = 100 - plot[leading_cols].fillna(0).sum(axis=1)
    return plot.drop(columns=["total"])


def first_year_table(df: pd.DataFrame) -> tuple[pd.DataFrame, pd.DataFrame]:
    rows = []
    for iso3, group in df.sort_values("year").groupby("iso3"):
        country = group["canonical_country"].iloc[0]
        row = {"iso3": iso3, "canonical_country": country}
        for threshold in [50, 75, 90]:
            hit = group[group["facebook"] >= threshold]
            row[f"first_fb_ge{threshold}_year"] = int(hit["year"].iloc[0]) if not hit.empty else ""
            row[f"ever_fb_ge{threshold}"] = int(not hit.empty)
        rows.append(row)
    country = pd.DataFrame(rows)

    summary_rows = []
    for threshold in [50, 75, 90]:
        col = f"first_fb_ge{threshold}_year"
        temp = country[country[col] != ""].copy()
        counts = temp.groupby(col)["iso3"].count().reset_index(name="n_countries")
        counts = counts.rename(columns={col: "first_year"})
        counts["threshold"] = f"facebook_ge{threshold}"
        summary_rows.append(counts)
    summary = pd.concat(summary_rows, ignore_index=True)
    summary = summary[["threshold", "first_year", "n_countries"]].sort_values(["threshold", "first_year"])
    return country.sort_values("iso3"), summary


def classify_country(row: pd.Series) -> str:
    if row["avg_facebook_2010_2016"] >= 75 and row["years_fb_ge75_2010_2016"] >= 5:
        return "facebook_centered"
    if row["avg_facebook_2010_2016"] >= 50 and row["years_fb_ge50_2010_2016"] >= 5:
        return "facebook_relevant"
    if row["avg_top_platform_share_2010_2016"] < 50:
        return "fragmented"
    return "non_facebook_centered"


def country_classification(df: pd.DataFrame) -> pd.DataFrame:
    era = df[df["year"].between(2010, 2016)].copy()
    rows = []
    for iso3, group in era.groupby("iso3"):
        top_counts = Counter(group["top_platform"].dropna())
        top_mode = top_counts.most_common(1)[0][0] if top_counts else ""
        rows.append(
            {
                "iso3": iso3,
                "canonical_country": group["canonical_country"].iloc[0],
                "focal_group": FOCAL_COUNTRIES.get(iso3, ""),
                "avg_facebook_2010_2016": group["facebook"].mean(),
                "median_facebook_2010_2016": group["facebook"].median(),
                "min_facebook_2010_2016": group["facebook"].min(),
                "max_facebook_2010_2016": group["facebook"].max(),
                "years_observed_2010_2016": group["year"].nunique(),
                "years_fb_ge50_2010_2016": int((group["facebook"] >= 50).sum()),
                "years_fb_ge75_2010_2016": int((group["facebook"] >= 75).sum()),
                "years_fb_ge90_2010_2016": int((group["facebook"] >= 90).sum()),
                "avg_top_platform_share_2010_2016": group["top_platform_share"].mean(),
                "avg_platform_hhi_2010_2016": group["platform_hhi"].mean(),
                "modal_top_platform_2010_2016": top_mode,
            }
        )
    out = pd.DataFrame(rows)
    out["classification_2010_2016"] = out.apply(classify_country, axis=1)
    return out.sort_values(["classification_2010_2016", "iso3"])


def period_summary(df: pd.DataFrame) -> pd.DataFrame:
    periods = [
        ("early_2009", 2009, 2009),
        ("rise_2010_2012", 2010, 2012),
        ("facebook_centered_2013_2016", 2013, 2016),
        ("fragmentation_2017_2019", 2017, 2019),
    ]
    rows = []
    for label, start, end in periods:
        group = df[df["year"].between(start, end)].copy()
        country_avg = group.groupby(["iso3", "canonical_country"]).agg(
            facebook=("facebook", "mean"),
            top_platform_share=("top_platform_share", "mean"),
            platform_hhi=("platform_hhi", "mean"),
        ).reset_index()
        rows.append(
            {
                "period": label,
                "start_year": start,
                "end_year": end,
                "n_countries": int(country_avg["iso3"].nunique()),
                "facebook_mean_country_avg": country_avg["facebook"].mean(),
                "facebook_median_country_avg": country_avg["facebook"].median(),
                "fb_ge50_country_share": 100 * (country_avg["facebook"] >= 50).mean(),
                "fb_ge75_country_share": 100 * (country_avg["facebook"] >= 75).mean(),
                "fb_ge90_country_share": 100 * (country_avg["facebook"] >= 90).mean(),
                "top_platform_share_mean_country_avg": country_avg["top_platform_share"].mean(),
                "platform_hhi_mean_country_avg": country_avg["platform_hhi"].mean(),
            }
        )
    return pd.DataFrame(rows)


def focal_country_summary(classes: pd.DataFrame, annual: pd.DataFrame) -> pd.DataFrame:
    focal = classes[classes["iso3"].isin(FOCAL_COUNTRIES)].copy()
    selected = annual[annual["iso3"].isin(FOCAL_COUNTRIES)].copy()
    early = selected[selected["year"].between(2010, 2016)]
    late = selected[selected["year"].between(2017, 2019)]
    add = early.groupby("iso3").agg(
        fb_2010=("facebook", lambda s: s[early.loc[s.index, "year"].eq(2010)].iloc[0] if any(early.loc[s.index, "year"].eq(2010)) else math.nan),
        fb_2012=("facebook", lambda s: s[early.loc[s.index, "year"].eq(2012)].iloc[0] if any(early.loc[s.index, "year"].eq(2012)) else math.nan),
        fb_2016=("facebook", lambda s: s[early.loc[s.index, "year"].eq(2016)].iloc[0] if any(early.loc[s.index, "year"].eq(2016)) else math.nan),
    ).reset_index()
    late_avg = late.groupby("iso3")["facebook"].mean().reset_index(name="avg_facebook_2017_2019")
    focal = focal.merge(add, on="iso3", how="left").merge(late_avg, on="iso3", how="left")
    return focal.sort_values(["focal_group", "iso3"])


def make_figures(year_summary: pd.DataFrame, top_plot: pd.DataFrame) -> List[str]:
    write_csv(FIGURE_DATA / "statcounter_04_facebook_dominance_country_share.csv", year_summary)
    draw_line_chart(
        FIG_DOMINANCE,
        year_summary,
        [
            {"column": "fb_ge50_share", "label": "Facebook >= 50", "color": COLORS["fb_ge50"]},
            {"column": "fb_ge75_share", "label": "Facebook >= 75", "color": COLORS["fb_ge75"]},
            {"column": "fb_ge90_share", "label": "Facebook >= 90", "color": COLORS["fb_ge90"]},
        ],
        "Country share with Facebook-dominant referrals",
        "Matched analysis-panel countries; annual StatCounter social-media referral shares",
        "Countries (%)",
        "Source: StatCounter Global Stats. Referral/page-view shares; descriptive audit.",
    )

    write_csv(FIGURE_DATA / "statcounter_05_top_platform_distribution.csv", top_plot)
    draw_line_chart(
        FIG_TOP_PLATFORM,
        top_plot,
        [
            {"column": "facebook", "label": "Facebook", "color": COLORS["facebook"]},
            {"column": "twitter", "label": "Twitter/X", "color": COLORS["twitter"]},
            {"column": "youtube", "label": "YouTube", "color": COLORS["youtube"]},
            {"column": "orkut", "label": "Orkut", "color": COLORS["orkut"]},
            {"column": "stumbleupon", "label": "StumbleUpon", "color": COLORS["stumbleupon"]},
            {"column": "other", "label": "Other", "color": COLORS["other"], "dash": "5,5"},
        ],
        "Leading social-media referral platform by country",
        "Share of matched countries where each platform is the annual leader",
        "Countries (%)",
        "Source: StatCounter Global Stats. Referral/page-view shares; descriptive audit.",
    )

    concentration = year_summary[
        [
            "year",
            "top_platform_share_mean",
            "top_platform_share_median",
            "platform_hhi_mean",
            "platform_hhi_median",
        ]
    ].copy()
    concentration["platform_hhi_mean_pct"] = 100 * concentration["platform_hhi_mean"]
    concentration["platform_hhi_median_pct"] = 100 * concentration["platform_hhi_median"]
    write_csv(FIGURE_DATA / "statcounter_06_platform_concentration.csv", concentration)
    draw_line_chart(
        FIG_CONCENTRATION,
        concentration,
        [
            {"column": "top_platform_share_mean", "label": "Top share mean", "color": COLORS["top_platform_share_mean"]},
            {"column": "top_platform_share_median", "label": "Top share median", "color": COLORS["top_platform_share_median"]},
            {"column": "platform_hhi_mean_pct", "label": "HHI mean x100", "color": COLORS["platform_hhi_mean_pct"]},
            {"column": "platform_hhi_median_pct", "label": "HHI median x100", "color": COLORS["platform_hhi_median_pct"]},
        ],
        "Platform concentration in social-media referrals",
        "Top-platform share and HHI among matched analysis-panel countries",
        "Percent / index x100",
        "Source: StatCounter Global Stats. Referral/page-view shares; descriptive audit.",
    )

    return [str(FIG_DOMINANCE), str(FIG_TOP_PLATFORM), str(FIG_CONCENTRATION)]


def main() -> None:
    ensure_dirs()
    df = load_panel()
    year_summary = by_year_summary(df)
    top_dist = top_platform_distribution(df)
    top_plot = top_platform_plot_data(top_dist)
    first_country, first_summary = first_year_table(df)
    classes = country_classification(df)
    periods = period_summary(df)
    focal = focal_country_summary(classes, df)
    figures = make_figures(year_summary, top_plot)

    write_csv(YEAR_SUMMARY_CSV, year_summary)
    write_csv(TOP_PLATFORM_CSV, top_dist)
    write_csv(FIRST_YEAR_CSV, first_country)
    write_csv(FIRST_YEAR_SUMMARY_CSV, first_summary)
    write_csv(COUNTRY_CLASS_CSV, classes)
    write_csv(PERIOD_SUMMARY_CSV, periods)
    write_csv(FOCAL_SUMMARY_CSV, focal)

    classification_counts = classes["classification_2010_2016"].value_counts().to_dict()
    modal_top_counts = classes["modal_top_platform_2010_2016"].value_counts().head(10).to_dict()

    summary = {
        "script": str(Path(__file__).resolve()),
        "input": str(YEAR_CSV),
        "n_country_years": int(len(df)),
        "n_countries": int(df["iso3"].nunique()),
        "year_range": [int(df["year"].min()), int(df["year"].max())],
        "classification_counts_2010_2016": classification_counts,
        "modal_top_platform_counts_2010_2016": modal_top_counts,
        "outputs": {
            "year_summary": str(YEAR_SUMMARY_CSV),
            "top_platform_distribution": str(TOP_PLATFORM_CSV),
            "country_classification": str(COUNTRY_CLASS_CSV),
            "first_year": str(FIRST_YEAR_CSV),
            "first_year_summary": str(FIRST_YEAR_SUMMARY_CSV),
            "period_summary": str(PERIOD_SUMMARY_CSV),
            "focal_summary": str(FOCAL_SUMMARY_CSV),
            "figures": figures,
        },
        "measurement_note": "StatCounter social-media data are platform shares among social-media referrals/page views, not users or total social-media adoption.",
    }
    SUMMARY_JSON.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
