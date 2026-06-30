"""Mobile diffusion and Facebook-dominance descriptive overlays.

Run from the project root:

    python code/python/10_mobile_facebook_overlays.py

This script reads the compact annual StatCounter sidecar created by
09_merge_statcounter_analysis_panel.py. It creates descriptive tables and
figures that put mobile-cellular diffusion next to Facebook's share of
country-level social-media referral traffic for focal countries.

No regressions are run and the main long GBD outcome panel is not modified.
"""

from __future__ import annotations

import csv
import html
import json
from datetime import date
from pathlib import Path
from typing import Iterable

import pandas as pd


PROJECT = Path(__file__).resolve().parents[2]
ANALYSIS = PROJECT / "data" / "analysis"
TABLES = PROJECT / "outputs" / "tables"
FIGURES = PROJECT / "outputs" / "figures"
FIGURE_DATA = FIGURES / "figure_data"
LOGS = PROJECT / "outputs" / "logs"
DOCS = PROJECT / "docs"

INPUT = ANALYSIS / "analysis_country_year_statcounter.csv"

FOCAL_YEAR_CSV = TABLES / "statcounter_mobile_facebook_focal_country_year.csv"
FOCAL_SUMMARY_CSV = TABLES / "statcounter_mobile_facebook_focal_summary.csv"
COUNTRY_TRANSITIONS_CSV = TABLES / "statcounter_mobile_facebook_country_transition_summary.csv"
TRANSITION_COUNTS_CSV = TABLES / "statcounter_mobile_facebook_transition_counts.csv"

FIG_G2012 = FIGURES / "statcounter_07_mobile_facebook_overlay_g2012.svg"
FIG_CONTEXT = FIGURES / "statcounter_08_mobile_facebook_overlay_context.svg"
FIG_SCATTER = FIGURES / "statcounter_09_mobile_facebook_timing_scatter.svg"

FIG_G2012_DATA = FIGURE_DATA / "statcounter_07_mobile_facebook_overlay_g2012.csv"
FIG_CONTEXT_DATA = FIGURE_DATA / "statcounter_08_mobile_facebook_overlay_context.csv"
FIG_SCATTER_DATA = FIGURE_DATA / "statcounter_09_mobile_facebook_timing_scatter.csv"

DOC_MD = DOCS / "statcounter_mobile_facebook_overlays.md"
SUMMARY_JSON = LOGS / "10_mobile_facebook_overlays_summary.json"

FOCAL_COUNTRIES = [
    ("LSO", "Lesotho", "G2012 strict-support country"),
    ("MLI", "Mali", "G2012 strict-support country"),
    ("SEN", "Senegal", "G2012 strict-support country"),
    ("CHN", "China", "G2012 influence country / different platform ecology"),
    ("IRN", "Iran", "influence-risk country"),
    ("SDN", "Sudan", "influence-risk country"),
    ("ZWE", "Zimbabwe", "influence-risk country"),
    ("MMR", "Myanmar", "context: conflict/social-media concern"),
    ("BRA", "Brazil", "reference country"),
    ("USA", "United States", "reference country"),
]

G2012_COUNTRIES = ["LSO", "MLI", "SEN", "CHN"]
CONTEXT_COUNTRIES = ["IRN", "SDN", "ZWE", "MMR", "BRA", "USA"]

COLORS = {
    "mobile": "#3E7A58",
    "facebook": "#2F5D8C",
    "threshold": "#B64A4A",
    "grid": "#E7E7E7",
    "axis": "#333333",
    "text": "#222222",
    "muted": "#666666",
    "gray": "#B8B8B8",
}


def ensure_dirs() -> None:
    for path in [TABLES, FIGURES, FIGURE_DATA, LOGS, DOCS]:
        path.mkdir(parents=True, exist_ok=True)


def write_csv(path: Path, df: pd.DataFrame) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    df.to_csv(path, index=False, quoting=csv.QUOTE_MINIMAL)


def esc(value: object) -> str:
    return html.escape("" if pd.isna(value) else str(value), quote=True)


def fmt(value: object, digits: int = 1) -> str:
    if value is None or pd.isna(value):
        return ""
    value = float(value)
    if abs(value - round(value)) < 10 ** (-(digits + 1)):
        return str(int(round(value)))
    return f"{value:.{digits}f}".rstrip("0").rstrip(".")


def load_data() -> pd.DataFrame:
    df = pd.read_csv(INPUT)
    numeric_cols = [
        "year",
        "mobile_cell_subs_per100",
        "internet_users_pct",
        "fixed_broadband_subs_per100",
        "sc_facebook",
        "sc_youtube",
        "sc_twitter",
        "sc_instagram",
        "sc_pinterest",
        "sc_reddit",
        "sc_top_share",
        "sc_hhi",
        "sc_core_present",
        "sc_fb_ge75",
        "sc_year_in_source",
    ]
    for col in numeric_cols:
        if col in df.columns:
            df[col] = pd.to_numeric(df[col], errors="coerce")
    df["sc_non_facebook"] = 100 - df["sc_facebook"]
    df["mobile_ge75"] = (df["mobile_cell_subs_per100"] >= 75).astype(int)
    df["mobile_ge100"] = (df["mobile_cell_subs_per100"] >= 100).astype(int)
    return df


def first_year_ge(group: pd.DataFrame, col: str, threshold: float) -> int | None:
    hits = group[group[col] >= threshold].sort_values("year")
    if hits.empty:
        return None
    return int(hits.iloc[0]["year"])


def value_in_year(group: pd.DataFrame, col: str, year: int | None) -> float | None:
    if year is None:
        return None
    hit = group[group["year"] == year]
    if hit.empty:
        return None
    value = hit.iloc[0][col]
    if pd.isna(value):
        return None
    return float(value)


def first_sc_at_or_after(group: pd.DataFrame, year: int | None) -> tuple[int | None, float | None]:
    if year is None:
        return None, None
    sc = group[(group["year"] >= year) & group["sc_facebook"].notna()].sort_values("year")
    if sc.empty:
        return None, None
    row = sc.iloc[0]
    return int(row["year"]), float(row["sc_facebook"])


def mean_between(group: pd.DataFrame, col: str, start: int, end: int) -> float | None:
    vals = group[(group["year"] >= start) & (group["year"] <= end)][col].dropna()
    if vals.empty:
        return None
    return float(vals.mean())


def build_country_transitions(df: pd.DataFrame) -> pd.DataFrame:
    focal_lookup = {iso3: (name, group) for iso3, name, group in FOCAL_COUNTRIES}
    rows = []
    for iso3, group in df.sort_values(["iso3", "year"]).groupby("iso3"):
        country = group["canonical_country"].dropna().iloc[0] if group["canonical_country"].notna().any() else iso3
        mobile75 = first_year_ge(group, "mobile_cell_subs_per100", 75)
        mobile100 = first_year_ge(group, "mobile_cell_subs_per100", 100)
        fb50 = first_year_ge(group, "sc_facebook", 50)
        fb75 = first_year_ge(group, "sc_facebook", 75)
        fb90 = first_year_ge(group, "sc_facebook", 90)
        sc_after_year, fb_after_mobile75 = first_sc_at_or_after(group, mobile75)
        sc = group[group["sc_facebook"].notna()].sort_values("year")
        if sc.empty:
            peak_year = None
            peak_value = None
        else:
            peak_row = sc.loc[sc["sc_facebook"].idxmax()]
            peak_year = int(peak_row["year"])
            peak_value = float(peak_row["sc_facebook"])

        if fb_after_mobile75 is None:
            fb_class = "not_observed"
        elif fb_after_mobile75 >= 75:
            fb_class = "facebook_centered"
        elif fb_after_mobile75 >= 50:
            fb_class = "facebook_relevant"
        else:
            fb_class = "not_facebook_centered"

        if mobile75 is None:
            mobile_era = "no_mobile75_by_2021"
        elif mobile75 <= 2008:
            mobile_era = "pre_statcounter_mobile75"
        elif mobile75 <= 2012:
            mobile_era = "mobile75_2009_2012"
        elif mobile75 <= 2016:
            mobile_era = "mobile75_2013_2016"
        else:
            mobile_era = "mobile75_2017_or_later"

        _, focal_group = focal_lookup.get(iso3, (None, "not focal"))
        rows.append(
            {
                "iso3": iso3,
                "canonical_country": country,
                "focal_group": focal_group,
                "mobile75_year": mobile75,
                "mobile100_year": mobile100,
                "facebook50_year": fb50,
                "facebook75_year": fb75,
                "facebook90_year": fb90,
                "facebook_at_mobile75": value_in_year(group, "sc_facebook", mobile75),
                "facebook_observed_at_or_after_mobile75_year": sc_after_year,
                "facebook_observed_at_or_after_mobile75": fb_after_mobile75,
                "facebook_class_at_or_after_mobile75": fb_class,
                "mobile75_era": mobile_era,
                "mobile_2009": value_in_year(group, "mobile_cell_subs_per100", 2009),
                "mobile_2012": value_in_year(group, "mobile_cell_subs_per100", 2012),
                "mobile_2016": value_in_year(group, "mobile_cell_subs_per100", 2016),
                "mobile_2019": value_in_year(group, "mobile_cell_subs_per100", 2019),
                "facebook_2009": value_in_year(group, "sc_facebook", 2009),
                "facebook_2012": value_in_year(group, "sc_facebook", 2012),
                "facebook_2016": value_in_year(group, "sc_facebook", 2016),
                "facebook_2019": value_in_year(group, "sc_facebook", 2019),
                "avg_facebook_2010_2016": mean_between(group, "sc_facebook", 2010, 2016),
                "avg_facebook_2017_2019": mean_between(group, "sc_facebook", 2017, 2019),
                "avg_mobile_2010_2016": mean_between(group, "mobile_cell_subs_per100", 2010, 2016),
                "avg_mobile_2017_2019": mean_between(group, "mobile_cell_subs_per100", 2017, 2019),
                "facebook_peak_year": peak_year,
                "facebook_peak_share": peak_value,
                "facebook_drop_peak_to_2019": None
                if peak_value is None or value_in_year(group, "sc_facebook", 2019) is None
                else peak_value - value_in_year(group, "sc_facebook", 2019),
                "non_facebook_2019": value_in_year(group, "sc_non_facebook", 2019),
                "n_statcounter_years": int(group["sc_facebook"].notna().sum()),
            }
        )
    return pd.DataFrame(rows)


def build_focal_year_table(df: pd.DataFrame) -> pd.DataFrame:
    meta = pd.DataFrame(FOCAL_COUNTRIES, columns=["iso3", "display_country", "focal_group"])
    out = df[df["iso3"].isin(meta["iso3"]) & df["year"].between(2000, 2019)].copy()
    out = out.merge(meta, on="iso3", how="left")
    cols = [
        "iso3",
        "display_country",
        "canonical_country",
        "focal_group",
        "year",
        "mobile_cell_subs_per100",
        "mobile_ge75",
        "mobile_ge100",
        "internet_users_pct",
        "fixed_broadband_subs_per100",
        "sc_facebook",
        "sc_non_facebook",
        "sc_fb_ge75",
        "sc_youtube",
        "sc_twitter",
        "sc_instagram",
        "sc_pinterest",
        "sc_reddit",
        "sc_top_platform",
        "sc_top_share",
        "sc_hhi",
        "sc_core_present",
        "sc_merge_status",
    ]
    return out[[col for col in cols if col in out.columns]].sort_values(["iso3", "year"])


def x_map(year: float, x0: float, width: float, x_min: float = 2000, x_max: float = 2019) -> float:
    return x0 + (float(year) - x_min) / (x_max - x_min) * width


def y_map(value: float, y0: float, height: float, y_min: float = 0, y_max: float = 160) -> float:
    return y0 + (y_max - float(value)) / (y_max - y_min) * height


def draw_small_multiple_figure(
    path: Path,
    df: pd.DataFrame,
    transitions: pd.DataFrame,
    countries: Iterable[str],
    title: str,
    subtitle: str,
    n_cols: int,
    width: int,
    height: int,
) -> None:
    countries = list(countries)
    n_rows = (len(countries) + n_cols - 1) // n_cols
    margin_left = 78
    margin_right = 42
    margin_top = 118
    margin_bottom = 88
    panel_gap_x = 58
    panel_gap_y = 70
    panel_w = (width - margin_left - margin_right - panel_gap_x * (n_cols - 1)) / n_cols
    panel_h = (height - margin_top - margin_bottom - panel_gap_y * (n_rows - 1)) / n_rows

    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
        '<rect width="100%" height="100%" fill="#FFFFFF"/>',
        f'<text x="{margin_left}" y="46" font-family="Arial, sans-serif" font-size="26" font-weight="700" fill="{COLORS["text"]}">{esc(title)}</text>',
        f'<text x="{margin_left}" y="76" font-family="Arial, sans-serif" font-size="15" fill="{COLORS["muted"]}">{esc(subtitle)}</text>',
    ]

    legend_y = 100
    legend_x = margin_left
    legend_items = [
        ("Mobile subscriptions per 100", COLORS["mobile"], ""),
        ("Facebook referral share", COLORS["facebook"], ""),
        ("75 threshold", COLORS["threshold"], "6 4"),
    ]
    for i, (label, color, dash) in enumerate(legend_items):
        x = legend_x + i * 250
        dash_attr = f' stroke-dasharray="{dash}"' if dash else ""
        parts.append(f'<line x1="{x}" y1="{legend_y}" x2="{x + 36}" y2="{legend_y}" stroke="{color}" stroke-width="3" stroke-linecap="round"{dash_attr}/>')
        parts.append(f'<text x="{x + 44}" y="{legend_y + 5}" font-family="Arial, sans-serif" font-size="13" fill="{COLORS["text"]}">{esc(label)}</text>')

    for idx, iso3 in enumerate(countries):
        row = idx // n_cols
        col = idx % n_cols
        px = margin_left + col * (panel_w + panel_gap_x)
        py = margin_top + row * (panel_h + panel_gap_y)
        g = df[(df["iso3"] == iso3) & df["year"].between(2000, 2019)].sort_values("year")
        trans = transitions[transitions["iso3"] == iso3]
        country = g["canonical_country"].dropna().iloc[0] if not g.empty and g["canonical_country"].notna().any() else iso3

        parts.append(f'<text x="{px}" y="{py - 18}" font-family="Arial, sans-serif" font-size="16" font-weight="700" fill="{COLORS["text"]}">{esc(country)}</text>')
        if not trans.empty:
            t = trans.iloc[0]
            sub = f"mobile75: {fmt(t['mobile75_year'], 0) or 'n/a'}; FB at/after: {fmt(t['facebook_observed_at_or_after_mobile75'], 1) or 'n/a'}"
            parts.append(f'<text x="{px + panel_w}" y="{py - 18}" text-anchor="end" font-family="Arial, sans-serif" font-size="12" fill="{COLORS["muted"]}">{esc(sub)}</text>')

        for tick in [0, 50, 75, 100, 150]:
            y = y_map(tick, py, panel_h)
            stroke = COLORS["threshold"] if tick == 75 else COLORS["grid"]
            dash = ' stroke-dasharray="6 4"' if tick == 75 else ""
            width_line = "1.3" if tick == 75 else "1"
            parts.append(f'<line x1="{px}" y1="{y:.2f}" x2="{px + panel_w}" y2="{y:.2f}" stroke="{stroke}" stroke-width="{width_line}"{dash}/>')
            parts.append(f'<text x="{px - 10}" y="{y + 4:.2f}" text-anchor="end" font-family="Arial, sans-serif" font-size="11" fill="{COLORS["muted"]}">{tick}</text>')

        for year in [2000, 2005, 2010, 2015, 2019]:
            x = x_map(year, px, panel_w)
            parts.append(f'<line x1="{x:.2f}" y1="{py}" x2="{x:.2f}" y2="{py + panel_h}" stroke="#F2F2F2" stroke-width="1"/>')
            parts.append(f'<text x="{x:.2f}" y="{py + panel_h + 20}" text-anchor="middle" font-family="Arial, sans-serif" font-size="11" fill="{COLORS["muted"]}">{year}</text>')

        if not trans.empty and pd.notna(trans.iloc[0]["mobile75_year"]):
            mt = int(trans.iloc[0]["mobile75_year"])
            if 2000 <= mt <= 2019:
                x = x_map(mt, px, panel_w)
                parts.append(f'<line x1="{x:.2f}" y1="{py}" x2="{x:.2f}" y2="{py + panel_h}" stroke="{COLORS["mobile"]}" stroke-width="1.5" stroke-dasharray="3 4"/>')

        parts.append(f'<line x1="{px}" y1="{py + panel_h}" x2="{px + panel_w}" y2="{py + panel_h}" stroke="{COLORS["axis"]}" stroke-width="1.2"/>')
        parts.append(f'<line x1="{px}" y1="{py}" x2="{px}" y2="{py + panel_h}" stroke="{COLORS["axis"]}" stroke-width="1.2"/>')

        for colname, color in [("mobile_cell_subs_per100", COLORS["mobile"]), ("sc_facebook", COLORS["facebook"])]:
            clean = g[["year", colname]].dropna()
            if clean.empty:
                continue
            points = " ".join(f"{x_map(r.year, px, panel_w):.2f},{y_map(getattr(r, colname), py, panel_h):.2f}" for r in clean.itertuples())
            parts.append(f'<polyline points="{points}" fill="none" stroke="{color}" stroke-width="3" stroke-linejoin="round" stroke-linecap="round"/>')

    note = "Common vertical scale: 0-160. StatCounter Facebook series starts in 2009. Sources: ITU/World Bank sidecar; StatCounter Global Stats."
    parts.append(f'<text x="{width - margin_right}" y="{height - 24}" text-anchor="end" font-family="Arial, sans-serif" font-size="11" fill="#777777">{esc(note)}</text>')
    parts.append("</svg>")
    path.write_text("\n".join(parts), encoding="utf-8")


def draw_scatter(path: Path, transitions: pd.DataFrame) -> None:
    data = transitions.dropna(subset=["mobile75_year", "facebook_observed_at_or_after_mobile75"]).copy()
    data = data[data["mobile75_year"].between(1995, 2019)]
    focal_iso = {iso3 for iso3, _, _ in FOCAL_COUNTRIES}

    width = 1120
    height = 720
    margin_left = 92
    margin_right = 52
    margin_top = 112
    margin_bottom = 88
    plot_w = width - margin_left - margin_right
    plot_h = height - margin_top - margin_bottom
    x_min, x_max = 1995, 2019
    y_min, y_max = 0, 100

    def sx(year: float) -> float:
        return margin_left + (float(year) - x_min) / (x_max - x_min) * plot_w

    def sy(value: float) -> float:
        return margin_top + (y_max - float(value)) / (y_max - y_min) * plot_h

    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
        '<rect width="100%" height="100%" fill="#FFFFFF"/>',
        f'<text x="{margin_left}" y="46" font-family="Arial, sans-serif" font-size="26" font-weight="700" fill="{COLORS["text"]}">Facebook share when mobile diffusion crosses 75</text>',
        f'<text x="{margin_left}" y="76" font-family="Arial, sans-serif" font-size="15" fill="{COLORS["muted"]}">All countries with observed mobile75 timing; focal countries are labeled</text>',
    ]

    for tick in [0, 25, 50, 75, 100]:
        y = sy(tick)
        stroke = COLORS["threshold"] if tick == 75 else COLORS["grid"]
        dash = ' stroke-dasharray="6 4"' if tick == 75 else ""
        parts.append(f'<line x1="{margin_left}" y1="{y:.2f}" x2="{width - margin_right}" y2="{y:.2f}" stroke="{stroke}" stroke-width="1.2"{dash}/>')
        parts.append(f'<text x="{margin_left - 12}" y="{y + 5:.2f}" text-anchor="end" font-family="Arial, sans-serif" font-size="13" fill="{COLORS["muted"]}">{tick}</text>')

    for year in range(x_min, x_max + 1):
        if year in [1995, 2000, 2005, 2010, 2012, 2015, 2019]:
            x = sx(year)
            stroke = COLORS["threshold"] if year == 2012 else "#F2F2F2"
            dash = ' stroke-dasharray="6 4"' if year == 2012 else ""
            parts.append(f'<line x1="{x:.2f}" y1="{margin_top}" x2="{x:.2f}" y2="{height - margin_bottom}" stroke="{stroke}" stroke-width="1"{dash}/>')
            parts.append(f'<text x="{x:.2f}" y="{height - margin_bottom + 28}" text-anchor="middle" font-family="Arial, sans-serif" font-size="13" fill="{COLORS["muted"]}">{year}</text>')

    for r in data.itertuples():
        x = sx(r.mobile75_year)
        y = sy(r.facebook_observed_at_or_after_mobile75)
        is_focal = r.iso3 in focal_iso
        fill = COLORS["threshold"] if is_focal else COLORS["gray"]
        radius = 5.8 if is_focal else 3.8
        opacity = "0.95" if is_focal else "0.55"
        parts.append(f'<circle cx="{x:.2f}" cy="{y:.2f}" r="{radius}" fill="{fill}" opacity="{opacity}"/>')
        if is_focal:
            dx = 7
            dy = -7
            parts.append(f'<text x="{x + dx:.2f}" y="{y + dy:.2f}" font-family="Arial, sans-serif" font-size="12" font-weight="700" fill="{COLORS["text"]}">{esc(r.iso3)}</text>')

    parts.append(f'<line x1="{margin_left}" y1="{height - margin_bottom}" x2="{width - margin_right}" y2="{height - margin_bottom}" stroke="{COLORS["axis"]}" stroke-width="1.4"/>')
    parts.append(f'<line x1="{margin_left}" y1="{margin_top}" x2="{margin_left}" y2="{height - margin_bottom}" stroke="{COLORS["axis"]}" stroke-width="1.4"/>')
    parts.append(f'<text x="{width / 2:.2f}" y="{height - 28}" text-anchor="middle" font-family="Arial, sans-serif" font-size="14" fill="{COLORS["text"]}">First year mobile subscriptions reach 75 per 100 people</text>')
    parts.append(f'<text transform="translate(26,{margin_top + plot_h / 2:.2f}) rotate(-90)" text-anchor="middle" font-family="Arial, sans-serif" font-size="14" fill="{COLORS["text"]}">Facebook share of social-media referrals (%)</text>')
    note = "For countries crossing mobile75 before 2009, y uses the first available StatCounter year at/after crossing."
    parts.append(f'<text x="{width - margin_right}" y="{height - 20}" text-anchor="end" font-family="Arial, sans-serif" font-size="11" fill="#777777">{esc(note)}</text>')
    parts.append("</svg>")
    path.write_text("\n".join(parts), encoding="utf-8")


def build_transition_counts(transitions: pd.DataFrame) -> pd.DataFrame:
    counts = (
        transitions.groupby(["mobile75_era", "facebook_class_at_or_after_mobile75"], dropna=False)
        .size()
        .reset_index(name="n_countries")
        .sort_values(["mobile75_era", "facebook_class_at_or_after_mobile75"])
    )
    totals = transitions.groupby("mobile75_era", dropna=False).size().reset_index(name="era_total")
    counts = counts.merge(totals, on="mobile75_era", how="left")
    counts["share_within_mobile75_era"] = 100 * counts["n_countries"] / counts["era_total"]
    return counts


def write_markdown_doc(focal_summary: pd.DataFrame, transition_counts: pd.DataFrame) -> None:
    focal = focal_summary.set_index("iso3")
    strict = [iso for iso in ["LSO", "MLI", "SEN"] if iso in focal.index]
    strict_bits = []
    for iso in strict:
        row = focal.loc[iso]
        strict_bits.append(
            f"- {row['canonical_country']}: mobile75 in {fmt(row['mobile75_year'], 0)}, "
            f"Facebook at/after mobile75 = {fmt(row['facebook_observed_at_or_after_mobile75'], 1)} "
            f"in {fmt(row['facebook_observed_at_or_after_mobile75_year'], 0)}."
        )

    china_line = ""
    if "CHN" in focal.index:
        row = focal.loc["CHN"]
        china_line = (
            f"- China is very different: mobile75 in {fmt(row['mobile75_year'], 0)}, "
            f"but Facebook at/after mobile75 = {fmt(row['facebook_observed_at_or_after_mobile75'], 1)} "
            f"in {fmt(row['facebook_observed_at_or_after_mobile75_year'], 0)}."
        )

    fb_centered_counts = transition_counts[
        transition_counts["facebook_class_at_or_after_mobile75"] == "facebook_centered"
    ]
    count_lines = []
    for row in fb_centered_counts.itertuples():
        count_lines.append(
            f"- {row.mobile75_era}: {int(row.n_countries)} of {int(row.era_total)} countries "
            f"({fmt(row.share_within_mobile75_era, 1)} percent) were Facebook-centered at/after mobile75."
        )

    text = f"""# Mobile Diffusion and Facebook-Dominance Overlays

Date: {date.today().isoformat()}

## Purpose

This descriptive audit puts ITU mobile-cellular subscriptions per 100 people next to StatCounter's Facebook share of social-media referral traffic for the focal countries used in the recent staggered-DID influence checks.

It is a proxy-validation and interpretation exercise only. It does not run regressions and does not modify the main long GBD outcome panel.

## Inputs

- `data/analysis/analysis_country_year_statcounter.csv`

## Outputs

Tables:

- `outputs/tables/statcounter_mobile_facebook_focal_country_year.csv`
- `outputs/tables/statcounter_mobile_facebook_focal_summary.csv`
- `outputs/tables/statcounter_mobile_facebook_country_transition_summary.csv`
- `outputs/tables/statcounter_mobile_facebook_transition_counts.csv`

Figures:

- `outputs/figures/statcounter_07_mobile_facebook_overlay_g2012.svg`
- `outputs/figures/statcounter_08_mobile_facebook_overlay_context.svg`
- `outputs/figures/statcounter_09_mobile_facebook_timing_scatter.svg`

Figure-data CSVs are saved in `outputs/figures/figure_data/`.

## Main Read

For the strict-support G2012 countries:

{chr(10).join(strict_bits)}

{china_line}

This supports treating Lesotho, Mali, and Senegal as cases where mobile diffusion coincided with a Facebook-centered social-media referral environment. China should remain a special platform-ecology case rather than evidence for a Facebook-centered mechanism.

Across the full country-year sidecar, the mobile75 timing classes show:

{chr(10).join(count_lines)}

## Interpretation Discipline

The figures should not be described as measuring social-media use volume or youth-specific use. StatCounter measures the composition of social-media referrals in its tracked web traffic. The safe interpretation is that these overlays characterize the platform environment observed around mobile diffusion, especially whether mobile diffusion coincided with a Facebook-centered referral ecology.
"""
    DOC_MD.write_text(text, encoding="utf-8")


def main() -> None:
    ensure_dirs()
    df = load_data()

    transitions = build_country_transitions(df)
    focal_year = build_focal_year_table(df)
    focal_summary = transitions[transitions["iso3"].isin([iso3 for iso3, _, _ in FOCAL_COUNTRIES])].copy()
    focal_order = {iso3: i for i, (iso3, _, _) in enumerate(FOCAL_COUNTRIES)}
    focal_summary["focal_order"] = focal_summary["iso3"].map(focal_order)
    focal_summary = focal_summary.sort_values("focal_order").drop(columns=["focal_order"])
    transition_counts = build_transition_counts(transitions)

    write_csv(FOCAL_YEAR_CSV, focal_year)
    write_csv(FOCAL_SUMMARY_CSV, focal_summary)
    write_csv(COUNTRY_TRANSITIONS_CSV, transitions)
    write_csv(TRANSITION_COUNTS_CSV, transition_counts)

    g2012_data = df[df["iso3"].isin(G2012_COUNTRIES) & df["year"].between(2000, 2019)].copy()
    context_data = df[df["iso3"].isin(CONTEXT_COUNTRIES) & df["year"].between(2000, 2019)].copy()
    scatter_data = transitions.dropna(subset=["mobile75_year", "facebook_observed_at_or_after_mobile75"]).copy()

    write_csv(FIG_G2012_DATA, g2012_data)
    write_csv(FIG_CONTEXT_DATA, context_data)
    write_csv(FIG_SCATTER_DATA, scatter_data)

    draw_small_multiple_figure(
        FIG_G2012,
        df,
        transitions,
        G2012_COUNTRIES,
        "Mobile diffusion and Facebook dominance: G2012 countries",
        "Mobile subscriptions per 100 and Facebook share of StatCounter social-media referrals",
        n_cols=2,
        width=1280,
        height=900,
    )
    draw_small_multiple_figure(
        FIG_CONTEXT,
        df,
        transitions,
        CONTEXT_COUNTRIES,
        "Mobile diffusion and Facebook dominance: context countries",
        "Influence-risk, Myanmar-context, and reference countries",
        n_cols=2,
        width=1280,
        height=1250,
    )
    draw_scatter(FIG_SCATTER, transitions)
    write_markdown_doc(focal_summary, transition_counts)

    summary = {
        "input": str(INPUT),
        "rows_read": int(len(df)),
        "countries": int(df["iso3"].nunique()),
        "focal_countries": [iso3 for iso3, _, _ in FOCAL_COUNTRIES],
        "outputs": {
            "tables": [
                str(FOCAL_YEAR_CSV),
                str(FOCAL_SUMMARY_CSV),
                str(COUNTRY_TRANSITIONS_CSV),
                str(TRANSITION_COUNTS_CSV),
            ],
            "figures": [str(FIG_G2012), str(FIG_CONTEXT), str(FIG_SCATTER)],
            "doc": str(DOC_MD),
        },
    }
    SUMMARY_JSON.write_text(json.dumps(summary, indent=2), encoding="utf-8")

    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
