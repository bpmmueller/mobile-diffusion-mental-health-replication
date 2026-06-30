"""Create mobile-subscription paths by DID_021 mobile-75 treatment cohort.

Run from the project root with the bundled Python runtime, for example:

    python code/python/17_mobile75_cohort_paths_figure.py

The figure uses the DID_021 threshold-75 clean two-year treatment cohorts and
plots annual mean mobile-cellular subscriptions per 100 people from 1990 to
2021 for each cohort. Line width is scaled by the number of countries in the
cohort. The script writes SVG, PNG, plotted data, cohort counts, a short report,
and a summary JSON. It does not run regressions.
"""

from __future__ import annotations

import csv
import html
import json
import math
import os
from datetime import date
from pathlib import Path
from typing import Callable

import pandas as pd
from PIL import Image, ImageDraw, ImageFont


PROJECT = Path(__file__).resolve().parents[2]
ANALYSIS = PROJECT / "data" / "analysis"
TABLES = PROJECT / "outputs" / "tables"
FIGURES = PROJECT / "outputs" / "figures"
FIGURE_DATA = FIGURES / "figure_data"
DOCS = PROJECT / "docs"
LOGS = PROJECT / "outputs" / "logs"

COUNTRY_YEAR = ANALYSIS / "analysis_country_year_statcounter.csv"
ANALYSIS_PANEL = ANALYSIS / "analysis_panel_long.csv"
TIMING = TABLES / "did_021_country_timing_biennial.csv"

OUT_SVG = FIGURES / "paper_mobile75_cohort_paths.svg"
OUT_PNG = FIGURES / "paper_mobile75_cohort_paths.png"
OUT_DATA = FIGURE_DATA / "paper_mobile75_cohort_paths_data.csv"
OUT_COUNTS = TABLES / "paper_mobile75_cohort_paths_country_counts.csv"
OUT_SAMPLE_COUNTRIES = TABLES / "paper_mobile75_cohort_paths_sample_countries.csv"
REPORT_MD = DOCS / "paper_mobile75_cohort_paths_figure.md"
SUMMARY_JSON = LOGS / "17_mobile75_cohort_paths_figure_summary.json"

THRESHOLD = 75
YEAR_MIN = 1990
YEAR_MAX = 2021
SAMPLE_OUTCOME = "depression"
SAMPLE_MEASURE = "prevalence"
SAMPLE_METRIC = "percent"
SAMPLE_AGE = "all_ages"
SAMPLE_SEX = "both"

PALETTE = {
    2002: "#5B8C5A",
    2004: "#3F7CAC",
    2006: "#2699A6",
    2008: "#A23E97",
    2010: "#1F5A7A",
    2012: "#C0602C",
    2014: "#6B8E5A",
    2016: "#7B6AA7",
    2018: "#4D908E",
    0: "#111111",
}

LABEL_OFFSETS = {
    2002: -20,
    2004: -10,
    2006: 10,
    2008: -14,
    2010: 12,
    2012: -8,
    2014: -6,
    2016: 10,
    2018: -12,
    0: -18,
}


def ensure_dirs() -> None:
    for path in [FIGURES, FIGURE_DATA, TABLES, DOCS, LOGS]:
        path.mkdir(parents=True, exist_ok=True)


def cohort_label(value: float | int) -> str:
    value = int(value)
    if value == 0:
        return "Never treated"
    return f"G{value}"


def load_inputs() -> tuple[pd.DataFrame, pd.DataFrame]:
    mobile = pd.read_csv(
        COUNTRY_YEAR,
        usecols=["iso3", "canonical_country", "year", "mobile_cell_subs_per100"],
    )
    timing = pd.read_csv(TIMING)

    mobile["year"] = pd.to_numeric(mobile["year"], errors="coerce")
    mobile["mobile_cell_subs_per100"] = pd.to_numeric(
        mobile["mobile_cell_subs_per100"], errors="coerce"
    )

    timing["threshold"] = pd.to_numeric(timing["threshold"], errors="coerce")
    timing["first_persist_year"] = pd.to_numeric(
        timing["first_persist_year"], errors="coerce"
    )
    timing["g_persist_period"] = pd.to_numeric(
        timing["g_persist_period"], errors="coerce"
    )

    timing = timing[timing["threshold"] == THRESHOLD].copy()
    timing = timing[timing["g_persist_period"].notna()].copy()
    timing["g_persist_period"] = timing["g_persist_period"].astype(int)
    timing["cohort_label"] = timing["g_persist_period"].map(cohort_label)
    timing["cohort_sort"] = timing["g_persist_period"].replace({0: 9999})
    timing["plot_group"] = timing["g_persist_period"]

    return mobile, timing


def build_did_sample_countries(timing: pd.DataFrame) -> pd.DataFrame:
    """Reconstruct the DID_021 benchmark country set for the plot.

    The graph is descriptive, but the line weights should match the country
    counts in the benchmark DID_021 all-ages, both-sex depression sample. This
    requires the same complete-pair and transition-period exclusions used in
    the Stata DID_021 script.
    """
    usecols = [
        "iso3",
        "canonical_country",
        "year",
        "cause_std",
        "measure_std",
        "metric_std",
        "age_std",
        "sex_std",
        "val",
        "ln_gdp_pc_ppp_2021",
    ]
    chunks: list[pd.DataFrame] = []
    for chunk in pd.read_csv(ANALYSIS_PANEL, usecols=usecols, chunksize=250_000):
        chunk["year"] = pd.to_numeric(chunk["year"], errors="coerce")
        keep = (
            (chunk["cause_std"] == SAMPLE_OUTCOME)
            & (chunk["measure_std"] == SAMPLE_MEASURE)
            & (chunk["metric_std"] == SAMPLE_METRIC)
            & (chunk["age_std"] == SAMPLE_AGE)
            & (chunk["sex_std"] == SAMPLE_SEX)
            & (chunk["year"] >= 2000)
            & (chunk["year"] <= 2019)
        )
        filtered = chunk.loc[
            keep,
            ["iso3", "canonical_country", "year", "val", "ln_gdp_pc_ppp_2021"],
        ].copy()
        if not filtered.empty:
            chunks.append(filtered)

    if not chunks:
        raise ValueError("No benchmark DID_021 sample rows found in analysis_panel_long.csv.")

    panel = pd.concat(chunks, ignore_index=True)
    panel["val"] = pd.to_numeric(panel["val"], errors="coerce")
    panel["ln_gdp_pc_ppp_2021"] = pd.to_numeric(
        panel["ln_gdp_pc_ppp_2021"], errors="coerce"
    )
    panel["period_start"] = 2000 + 2 * ((panel["year"].astype(int) - 2000) // 2)
    panel["period_end"] = panel["period_start"] + 1
    panel = panel[(panel["period_start"] >= 2000) & (panel["period_end"] <= 2019)].copy()

    biennial = (
        panel.groupby(["iso3", "canonical_country", "period_start", "period_end"], as_index=False)
        .agg(
            outcome_pp=("val", "mean"),
            ln_gdp_pc_ppp_2021=("ln_gdp_pc_ppp_2021", "mean"),
            n_outcome_years=("val", "count"),
            n_gdp_years=("ln_gdp_pc_ppp_2021", "count"),
        )
    )

    sample = biennial.merge(
        timing[
            [
                "iso3",
                "canonical_country",
                "first_persist_year",
                "drop_transition_period",
                "g_persist_period",
                "cohort_label",
                "plot_group",
                "treatment_status",
            ]
        ],
        on="iso3",
        how="inner",
        suffixes=("", "_timing"),
    )
    sample["mixed_transition_period"] = (
        sample["drop_transition_period"].notna()
        & (sample["period_start"] == sample["drop_transition_period"])
    )
    sample["complete_pair"] = (sample["n_outcome_years"] == 2) & (sample["n_gdp_years"] == 2)
    sample["sample_did"] = (
        sample["complete_pair"]
        & (~sample["mixed_transition_period"])
        & sample["outcome_pp"].notna()
        & sample["ln_gdp_pc_ppp_2021"].notna()
        & sample["g_persist_period"].notna()
    )

    sample_countries = (
        sample.loc[sample["sample_did"], [
            "iso3",
            "canonical_country",
            "first_persist_year",
            "g_persist_period",
            "cohort_label",
            "plot_group",
            "treatment_status",
        ]]
        .drop_duplicates()
        .sort_values(["plot_group", "iso3"])
    )
    sample_countries.to_csv(OUT_SAMPLE_COUNTRIES, index=False, quoting=csv.QUOTE_MINIMAL)
    return sample_countries


def build_plot_data(mobile: pd.DataFrame, sample_countries: pd.DataFrame) -> tuple[pd.DataFrame, pd.DataFrame]:
    counts = (
        sample_countries.groupby(["plot_group", "cohort_label"], as_index=False)
        .agg(
            n_countries=("iso3", "nunique"),
            first_persist_min=("first_persist_year", "min"),
            first_persist_max=("first_persist_year", "max"),
        )
        .sort_values("plot_group")
    )
    counts["cohort_sort"] = counts["plot_group"].replace({0: 9999})
    counts = counts.sort_values("cohort_sort").drop(columns=["cohort_sort"])

    merged = mobile.merge(
        sample_countries[["iso3", "plot_group", "cohort_label"]],
        on="iso3",
        how="inner",
    )
    merged = merged[(merged["year"] >= YEAR_MIN) & (merged["year"] <= YEAR_MAX)].copy()

    annual = (
        merged.groupby(["plot_group", "cohort_label", "year"], as_index=False)
        .agg(
            mean_mobile_subs_per100=("mobile_cell_subs_per100", "mean"),
            n_countries_nonmissing=("mobile_cell_subs_per100", "count"),
        )
        .merge(counts[["plot_group", "n_countries"]], on="plot_group", how="left")
    )
    annual["cohort_sort"] = annual["plot_group"].replace({0: 9999})
    annual = annual.sort_values(["cohort_sort", "year"]).drop(columns=["cohort_sort"])

    annual.to_csv(OUT_DATA, index=False, quoting=csv.QUOTE_MINIMAL)
    counts.to_csv(OUT_COUNTS, index=False, quoting=csv.QUOTE_MINIMAL)
    return annual, counts


def line_width(n: int, min_n: int, max_n: int) -> float:
    if max_n <= min_n:
        return 2.4
    scaled = (math.sqrt(n) - math.sqrt(min_n)) / (math.sqrt(max_n) - math.sqrt(min_n))
    return 1.1 + 3.6 * scaled


def y_axis_max(data: pd.DataFrame) -> int:
    observed = data["mean_mobile_subs_per100"].dropna()
    if observed.empty:
        return 160
    return int(max(160, math.ceil(float(observed.max()) / 20) * 20))


def svg_text(
    x: float,
    y: float,
    text: str,
    *,
    size: int = 12,
    fill: str = "#333333",
    anchor: str = "start",
    weight: str = "400",
    rotate: float | None = None,
    halo: bool = False,
) -> str:
    transform = f' transform="rotate({rotate} {x:.1f} {y:.1f})"' if rotate is not None else ""
    halo_attrs = (
        ' stroke="#FFFFFF" stroke-width="4" paint-order="stroke fill"'
        if halo
        else ""
    )
    return (
        f'<text x="{x:.1f}" y="{y:.1f}" text-anchor="{anchor}"{transform}'
        f' font-family="Arial, sans-serif" font-size="{size}"'
        f' font-weight="{weight}" fill="{fill}"{halo_attrs}>'
        f"{html.escape(str(text))}</text>"
    )


def svg_line(
    x1: float,
    y1: float,
    x2: float,
    y2: float,
    *,
    stroke: str,
    width: float = 1.0,
    opacity: float = 1.0,
    dash: str | None = None,
) -> str:
    dash_attr = f' stroke-dasharray="{dash}"' if dash else ""
    return (
        f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}"'
        f' stroke="{stroke}" stroke-width="{width:.2f}" opacity="{opacity:.2f}"'
        f'{dash_attr}/>'
    )


def polyline_points(df: pd.DataFrame, x_map: Callable[[float], float], y_map: Callable[[float], float]) -> str:
    rows = df[["year", "mean_mobile_subs_per100"]].dropna().sort_values("year")
    return " ".join(
        f"{x_map(float(row.year)):.1f},{y_map(float(row.mean_mobile_subs_per100)):.1f}"
        for row in rows.itertuples()
    )


def interpolated_y(group: pd.DataFrame, label_year: int) -> float | None:
    exact = group[group["year"] == label_year]["mean_mobile_subs_per100"].dropna()
    if not exact.empty:
        return float(exact.iloc[0])
    valid = group[["year", "mean_mobile_subs_per100"]].dropna().sort_values("year")
    if valid.empty:
        return None
    nearest_idx = (valid["year"] - label_year).abs().idxmin()
    return float(valid.loc[nearest_idx, "mean_mobile_subs_per100"])


def label_position(group: pd.DataFrame, plot_group: int) -> tuple[float, float, str]:
    if plot_group == 0:
        label_year = 2015
        label = "Never treated"
    else:
        label_year = max(YEAR_MIN + 1, min(YEAR_MAX - 1, plot_group - 1))
        label = str(plot_group)
    y_value = interpolated_y(group, label_year)
    if y_value is None:
        y_value = THRESHOLD
    y_value = y_value + LABEL_OFFSETS.get(plot_group, 0)
    return float(label_year) + 0.15, y_value, label


def draw_svg(data: pd.DataFrame, counts: pd.DataFrame) -> None:
    width = 1120
    height = 720
    margin_left = 88
    margin_right = 118
    margin_top = 82
    margin_bottom = 112
    plot_w = width - margin_left - margin_right
    plot_h = height - margin_top - margin_bottom
    y_max = y_axis_max(data)
    grid = "#DDDDDD"
    axis = "#555555"

    def x_map(year: float) -> float:
        return margin_left + (year - YEAR_MIN) / (YEAR_MAX - YEAR_MIN) * plot_w

    def y_map(value: float) -> float:
        return margin_top + plot_h - (value / y_max) * plot_h

    min_n = int(counts["n_countries"].min())
    max_n = int(counts["n_countries"].max())

    parts: list[str] = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
        '<rect width="100%" height="100%" fill="#FFFFFF"/>',
        svg_text(width / 2, 39, "Mobile-cellular subscriptions by treatment cohort", size=24, weight="600", anchor="middle"),
        svg_text(width / 2, 63, "Annual cohort means; line width scaled by number of countries", size=13, fill="#666666", anchor="middle"),
    ]

    for y_tick in range(0, y_max + 1, 20):
        y = y_map(y_tick)
        parts.append(svg_line(margin_left, y, width - margin_right, y, stroke=grid, width=1))
        parts.append(svg_text(margin_left - 12, y + 4, str(y_tick), size=11, fill=axis, anchor="end"))

    parts.append(
        svg_line(
            margin_left,
            y_map(THRESHOLD),
            width - margin_right,
            y_map(THRESHOLD),
            stroke="#C33131",
            width=2.2,
        )
    )
    parts.append(svg_text(width - margin_right + 8, y_map(THRESHOLD) + 4, "75", size=12, fill="#9A1E1E", weight="600"))

    parts.append(svg_line(margin_left, margin_top + plot_h, width - margin_right, margin_top + plot_h, stroke=axis, width=1.1))
    parts.append(svg_line(margin_left, margin_top, margin_left, margin_top + plot_h, stroke=axis, width=1.1))

    for year in range(YEAR_MIN, YEAR_MAX + 1):
        x = x_map(year)
        tick_h = 7 if year % 5 == 0 else 4
        parts.append(svg_line(x, margin_top + plot_h, x, margin_top + plot_h + tick_h, stroke=axis, width=0.9))
        parts.append(svg_text(x - 2, margin_top + plot_h + 29, str(year), size=10, fill=axis, anchor="end", rotate=-90))

    parts.append(svg_text(24, margin_top + plot_h / 2, "Subscriptions per 100 people", size=14, fill=axis, anchor="middle", rotate=-90))
    parts.append(svg_text(margin_left + plot_w / 2, height - 30, "Year", size=14, fill=axis, anchor="middle"))

    for row in counts.sort_values("plot_group").itertuples():
        group_id = int(row.plot_group)
        group = data[data["plot_group"] == group_id]
        if group.empty:
            continue
        color = PALETTE.get(group_id, "#777777")
        width_line = line_width(int(row.n_countries), min_n, max_n)
        points = polyline_points(group, x_map, y_map)
        opacity = 0.95 if group_id != 0 else 1.0
        parts.append(
            f'<polyline points="{points}" fill="none" stroke="{color}"'
            f' stroke-width="{width_line:.2f}" stroke-linecap="round"'
            f' stroke-linejoin="round" opacity="{opacity:.2f}"/>'
        )

    for row in counts.sort_values("plot_group").itertuples():
        group_id = int(row.plot_group)
        group = data[data["plot_group"] == group_id]
        if group.empty:
            continue
        label_x_year, label_y_value, label = label_position(group, group_id)
        x = x_map(label_x_year)
        y = y_map(max(0, min(y_max, label_y_value)))
        color = PALETTE.get(group_id, "#555555")
        parts.append(svg_text(x, y, label, size=13, fill=color, anchor="start", weight="600", halo=True))

    parts.append(
        svg_text(
            margin_left,
            height - 8,
            "Notes: DID_021 threshold-75 cohorts; benchmark all-ages both-sex depression sample. Never treated means g=0.",
            size=11,
            fill="#666666",
        )
    )
    parts.append("</svg>")
    OUT_SVG.write_text("\n".join(parts), encoding="utf-8")


def load_font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates: list[Path] = []
    if os.environ.get("WINDIR"):
        font_dir = Path(os.environ["WINDIR"]) / "Fonts"
        candidates.extend(
            [
                font_dir / ("arialbd.ttf" if bold else "arial.ttf"),
                font_dir / ("calibrib.ttf" if bold else "calibri.ttf"),
                font_dir / ("segoeuib.ttf" if bold else "segoeui.ttf"),
            ]
        )
    candidates.extend(
        [
            Path("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf" if bold else "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"),
            Path("/Library/Fonts/Arial Bold.ttf" if bold else "/Library/Fonts/Arial.ttf"),
        ]
    )
    for candidate in candidates:
        if candidate.exists():
            return ImageFont.truetype(str(candidate), size=size)
    return ImageFont.load_default()


def draw_rotated_text(
    image: Image.Image,
    xy: tuple[float, float],
    text: str,
    font: ImageFont.ImageFont,
    fill: str,
    angle: float,
    anchor: str = "mm",
) -> None:
    tmp = Image.new("RGBA", (120, 40), (255, 255, 255, 0))
    draw = ImageDraw.Draw(tmp)
    bbox = draw.textbbox((0, 0), text, font=font)
    w = bbox[2] - bbox[0] + 8
    h = bbox[3] - bbox[1] + 8
    tmp = Image.new("RGBA", (w, h), (255, 255, 255, 0))
    draw = ImageDraw.Draw(tmp)
    draw.text((4, 4), text, font=font, fill=fill)
    rotated = tmp.rotate(angle, expand=True, resample=Image.Resampling.BICUBIC)
    x, y = xy
    if anchor == "mm":
        x -= rotated.width / 2
        y -= rotated.height / 2
    elif anchor == "ra":
        x -= rotated.width
    image.alpha_composite(rotated, (int(round(x)), int(round(y))))


def draw_text_with_halo(
    draw: ImageDraw.ImageDraw,
    xy: tuple[float, float],
    text: str,
    font: ImageFont.ImageFont,
    fill: str,
) -> None:
    x, y = xy
    for dx, dy in [(-2, 0), (2, 0), (0, -2), (0, 2), (-1, -1), (1, 1), (-1, 1), (1, -1)]:
        draw.text((x + dx, y + dy), text, font=font, fill="#FFFFFF")
    draw.text((x, y), text, font=font, fill=fill)


def draw_png(data: pd.DataFrame, counts: pd.DataFrame) -> None:
    width = 1600
    height = 1020
    margin_left = 126
    margin_right = 170
    margin_top = 116
    margin_bottom = 158
    plot_w = width - margin_left - margin_right
    plot_h = height - margin_top - margin_bottom
    y_max = y_axis_max(data)

    image = Image.new("RGBA", (width, height), "#FFFFFF")
    draw = ImageDraw.Draw(image)

    font_title = load_font(34, bold=True)
    font_subtitle = load_font(18)
    font_axis = load_font(20)
    font_tick = load_font(15)
    font_label = load_font(18, bold=True)
    font_note = load_font(15)

    def x_map(year: float) -> float:
        return margin_left + (year - YEAR_MIN) / (YEAR_MAX - YEAR_MIN) * plot_w

    def y_map(value: float) -> float:
        return margin_top + plot_h - (value / y_max) * plot_h

    min_n = int(counts["n_countries"].min())
    max_n = int(counts["n_countries"].max())
    grid = "#DDDDDD"
    axis = "#555555"

    draw.text((width / 2, 45), "Mobile-cellular subscriptions by treatment cohort", font=font_title, fill="#333333", anchor="mm")
    draw.text((width / 2, 82), "Annual cohort means; line width scaled by number of countries", font=font_subtitle, fill="#666666", anchor="mm")

    for y_tick in range(0, y_max + 1, 20):
        y = y_map(y_tick)
        draw.line((margin_left, y, width - margin_right, y), fill=grid, width=2)
        draw.text((margin_left - 16, y), str(y_tick), font=font_tick, fill=axis, anchor="rm")

    draw.line((margin_left, y_map(THRESHOLD), width - margin_right, y_map(THRESHOLD)), fill="#C33131", width=4)
    draw.text((width - margin_right + 12, y_map(THRESHOLD)), "75", font=font_tick, fill="#9A1E1E", anchor="lm")

    draw.line((margin_left, margin_top + plot_h, width - margin_right, margin_top + plot_h), fill=axis, width=2)
    draw.line((margin_left, margin_top, margin_left, margin_top + plot_h), fill=axis, width=2)

    for year in range(YEAR_MIN, YEAR_MAX + 1):
        x = x_map(year)
        tick_h = 11 if year % 5 == 0 else 6
        draw.line((x, margin_top + plot_h, x, margin_top + plot_h + tick_h), fill=axis, width=2)
        draw_rotated_text(image, (x, margin_top + plot_h + 45), str(year), font_tick, axis, 90)

    draw_rotated_text(image, (43, margin_top + plot_h / 2), "Subscriptions per 100 people", font_axis, axis, 90)
    draw.text((margin_left + plot_w / 2, height - 54), "Year", font=font_axis, fill=axis, anchor="mm")

    for row in counts.sort_values("plot_group").itertuples():
        group_id = int(row.plot_group)
        group = data[data["plot_group"] == group_id][["year", "mean_mobile_subs_per100"]].dropna().sort_values("year")
        if group.empty:
            continue
        pts = [(x_map(float(r.year)), y_map(float(r.mean_mobile_subs_per100))) for r in group.itertuples()]
        color = PALETTE.get(group_id, "#777777")
        width_line = max(2, int(round(line_width(int(row.n_countries), min_n, max_n) * 1.7)))
        if len(pts) > 1:
            draw.line(pts, fill=color, width=width_line, joint="curve")

    for row in counts.sort_values("plot_group").itertuples():
        group_id = int(row.plot_group)
        group = data[data["plot_group"] == group_id]
        if group.empty:
            continue
        label_x_year, label_y_value, label = label_position(group, group_id)
        x = x_map(label_x_year)
        y = y_map(max(0, min(y_max, label_y_value)))
        draw_text_with_halo(draw, (x, y - 10), label, font_label, PALETTE.get(group_id, "#555555"))

    note = "Notes: DID_021 threshold-75 cohorts; benchmark all-ages both-sex depression sample. Never treated means g=0."
    draw.text((margin_left, height - 18), note, font=font_note, fill="#666666", anchor="ls")
    image.convert("RGB").save(OUT_PNG, quality=95)


def write_report(data: pd.DataFrame, counts: pd.DataFrame) -> None:
    never = counts[counts["plot_group"] == 0]
    never_n = int(never["n_countries"].iloc[0]) if not never.empty else 0
    treated_counts = counts[counts["plot_group"] != 0].copy()
    count_lines = "\n".join(
        f"- {cohort_label(row.plot_group)}: {int(row.n_countries)} countries"
        for row in treated_counts.itertuples()
    )
    report = f"""# Mobile-75 Cohort Path Figure

Date: {date.today().isoformat()}

## Purpose

This figure plots annual mean mobile-cellular subscriptions per 100 people from
{YEAR_MIN} to {YEAR_MAX}, separately for the DID_021 threshold-{THRESHOLD}
clean two-year treatment cohorts in the benchmark all-ages, both-sex depression
sample.

## Construction

- Cohorts come from `outputs/tables/did_021_country_timing_biennial.csv`.
- The plotted exposure is `mobile_cell_subs_per100` from
  `data/analysis/analysis_country_year_statcounter.csv`.
- The plotted country set is reconstructed from `analysis_panel_long.csv` using
  the DID_021 complete-pair, GDP, and transition-period exclusions for the
  benchmark depression/all-ages/both-sex cell.
- The line labeled "Never treated" is `g_persist_period == 0` in DID_021. This
  means never treated or no clean post-treatment period in the 2000-2019 DID
  design, not necessarily literally never crossing the threshold after 2019.
- Line width is scaled by the number of countries in each cohort.
- The horizontal reference line is at {THRESHOLD} subscriptions per 100 people.

## Cohort Counts

{count_lines}
- Never treated: {never_n} countries

## Outputs

- SVG: `{OUT_SVG.relative_to(PROJECT)}`
- PNG: `{OUT_PNG.relative_to(PROJECT)}`
- Plotted data: `{OUT_DATA.relative_to(PROJECT)}`
- Cohort counts: `{OUT_COUNTS.relative_to(PROJECT)}`
- Sample countries: `{OUT_SAMPLE_COUNTRIES.relative_to(PROJECT)}`
"""
    REPORT_MD.write_text(report, encoding="utf-8")


def write_summary(data: pd.DataFrame, counts: pd.DataFrame) -> None:
    summary = {
        "script": str(Path(__file__).relative_to(PROJECT)),
        "created": date.today().isoformat(),
        "inputs": {
            "country_year": str(COUNTRY_YEAR),
            "analysis_panel": str(ANALYSIS_PANEL),
            "timing": str(TIMING),
        },
        "outputs": {
            "svg": str(OUT_SVG),
            "png": str(OUT_PNG),
            "figure_data": str(OUT_DATA),
            "country_counts": str(OUT_COUNTS),
            "sample_countries": str(OUT_SAMPLE_COUNTRIES),
            "report": str(REPORT_MD),
        },
        "threshold": THRESHOLD,
        "year_range": [YEAR_MIN, YEAR_MAX],
        "n_plot_rows": int(len(data)),
        "n_cohorts_including_never": int(counts["plot_group"].nunique()),
        "cohort_counts": {
            cohort_label(row.plot_group): int(row.n_countries)
            for row in counts.itertuples()
        },
        "note": "Never treated is DID_021 g_persist_period == 0.",
        "sample": {
            "outcome": SAMPLE_OUTCOME,
            "measure": SAMPLE_MEASURE,
            "metric": SAMPLE_METRIC,
            "age": SAMPLE_AGE,
            "sex": SAMPLE_SEX,
        },
    }
    SUMMARY_JSON.write_text(json.dumps(summary, indent=2), encoding="utf-8")


def main() -> None:
    ensure_dirs()
    mobile, timing = load_inputs()
    sample_countries = build_did_sample_countries(timing)
    data, counts = build_plot_data(mobile, sample_countries)
    draw_svg(data, counts)
    draw_png(data, counts)
    write_report(data, counts)
    write_summary(data, counts)
    print(json.dumps({"svg": str(OUT_SVG), "png": str(OUT_PNG), "data": str(OUT_DATA)}, indent=2))


if __name__ == "__main__":
    main()
