"""Create coefficient plots for TWFE_003 age/sex estimates.

Run from the project root:

    python code/python/06_twfe_003_coefficient_plots.py

The script reads the TWFE_003 plot-ready CSV and writes SVG coefficient plots.
It does not estimate regressions or modify analytical data.
"""

from __future__ import annotations

import csv
import html
import json
import math
from pathlib import Path
from typing import Iterable


PROJECT = Path(__file__).resolve().parents[2]
TABLES = PROJECT / "outputs" / "tables"
FIGURES = PROJECT / "outputs" / "figures"
FIGURE_DATA = FIGURES / "figure_data"
LOGS = PROJECT / "outputs" / "logs"

INPUT_CSV = TABLES / "twfe_003_age_sex_mobile_plot_data.csv"
PLOT_DATA_CSV = FIGURE_DATA / "twfe_003_coefficients_age_profile_plot_data.csv"
SUMMARY_JSON = LOGS / "06_twfe_003_coefficient_plots_summary.json"
REPORT_MD = FIGURES / "twfe_003_coefficient_plots_report.md"

COLORS = {
    "both": "#2F5D8C",
    "female": "#B64A4A",
    "male": "#3E7A58",
    "grid": "#E6E6E6",
    "axis": "#333333",
    "text": "#222222",
    "muted": "#666666",
    "light": "#F7F7F7",
}

SEX_LABELS = {
    "both": "Both sexes",
    "female": "Female",
    "male": "Male",
}

WINDOW_LABELS = {
    "era_2000_2019": "2000-2019",
    "era_2005_2019": "2005-2019",
}

OUTCOME_LABELS = {
    "depression": "Depression prevalence",
    "anxiety": "Anxiety prevalence",
}

AGE_PROFILE = {
    "depression": [
        "5_9",
        "10_14",
        "15_19",
        "20_24",
        "25_29",
        "30_34",
        "35_39",
        "40_44",
        "45_49",
        "50_69",
        "70_plus",
    ],
    "anxiety": [
        "5_9",
        "10_14",
        "15_19",
        "20_24",
        "25_29",
        "30_34",
        "35_39",
        "40_44",
        "45_49",
        "50_69",
    ],
}

AGE_LABELS = {
    "5_9": "5-9",
    "10_14": "10-14",
    "15_19": "15-19",
    "20_24": "20-24",
    "25_29": "25-29",
    "30_34": "30-34",
    "35_39": "35-39",
    "40_44": "40-44",
    "45_49": "45-49",
    "50_69": "50-69",
    "70_plus": "70+",
}


def esc(value: object) -> str:
    return html.escape(str(value), quote=True)


def to_float(value: str) -> float:
    if value is None or value == "":
        return math.nan
    return float(value)


def fmt(value: float, digits: int = 2) -> str:
    if value is None or math.isnan(value):
        return ""
    if abs(value) < 10 ** (-(digits + 1)):
        value = 0.0
    return f"{value:.{digits}f}"


def nice_step(span: float, target_ticks: int = 6) -> float:
    if span <= 0 or math.isnan(span):
        return 0.05
    raw = span / target_ticks
    exponent = math.floor(math.log10(raw))
    fraction = raw / (10**exponent)
    if fraction <= 1:
        nice_fraction = 1
    elif fraction <= 2:
        nice_fraction = 2
    elif fraction <= 5:
        nice_fraction = 5
    else:
        nice_fraction = 10
    return nice_fraction * (10**exponent)


def ticks(x_min: float, x_max: float) -> list[float]:
    step = nice_step(x_max - x_min)
    start = math.floor(x_min / step) * step
    end = math.ceil(x_max / step) * step
    values: list[float] = []
    value = start
    while value <= end + step / 2:
        values.append(round(value, 10))
        value += step
    return values


def load_rows() -> list[dict]:
    with INPUT_CSV.open("r", encoding="utf-8-sig", newline="") as fh:
        reader = csv.DictReader(fh)
        rows = list(reader)

    numeric_cols = [
        "age_start",
        "age_end",
        "year_min",
        "year_max",
        "n_obs",
        "n_countries",
        "beta_mobile_per100",
        "se_mobile_per100",
        "p_mobile",
        "ci95_low_mobile_per100",
        "ci95_high_mobile_per100",
        "mean_outcome_pp",
        "mean_mobile",
        "significant_5pct",
    ]
    for row in rows:
        for col in numeric_cols:
            row[col] = to_float(row.get(col, ""))
    return rows


def write_plot_data(rows: Iterable[dict]) -> None:
    FIGURE_DATA.mkdir(parents=True, exist_ok=True)
    fieldnames = [
        "outcome",
        "window",
        "sex",
        "age_group",
        "age_label",
        "age_order",
        "beta_mobile_per100",
        "se_mobile_per100",
        "p_mobile",
        "ci95_low_mobile_per100",
        "ci95_high_mobile_per100",
        "n_obs",
        "n_countries",
    ]
    with PLOT_DATA_CSV.open("w", encoding="utf-8", newline="") as fh:
        writer = csv.DictWriter(fh, fieldnames=fieldnames, lineterminator="\n")
        writer.writeheader()
        for row in rows:
            writer.writerow({key: row.get(key, "") for key in fieldnames})


def draw_coefficient_plot(
    path: Path,
    rows: list[dict],
    outcome: str,
    window: str,
    width: int = 1180,
) -> None:
    age_groups = AGE_PROFILE[outcome]
    sex_offsets = {"both": -10, "female": 0, "male": 10}
    height = 210 + len(age_groups) * 48
    margin_left = 118
    margin_right = 285
    margin_top = 112
    margin_bottom = 86
    plot_w = width - margin_left - margin_right
    plot_h = height - margin_top - margin_bottom

    values: list[float] = [0.0]
    for row in rows:
        if row["outcome"] == outcome and row["window"] == window and row["age_group"] in age_groups:
            values.extend(
                [
                    row["ci95_low_mobile_per100"],
                    row["ci95_high_mobile_per100"],
                    row["beta_mobile_per100"],
                ]
            )

    raw_min = min(values)
    raw_max = max(values)
    padding = max((raw_max - raw_min) * 0.12, 0.025)
    x_values = ticks(raw_min - padding, raw_max + padding)
    x_min = min(x_values)
    x_max = max(x_values)

    def x_map(value: float) -> float:
        return margin_left + (value - x_min) / (x_max - x_min) * plot_w

    def y_map(age_group: str, sex: str) -> float:
        idx = age_groups.index(age_group)
        if len(age_groups) == 1:
            base = margin_top + plot_h / 2
        else:
            base = margin_top + idx / (len(age_groups) - 1) * plot_h
        return base + sex_offsets[sex]

    title = f"TWFE_003: {OUTCOME_LABELS[outcome]} by age and sex"
    subtitle = (
        f"{WINDOW_LABELS[window]}. Coefficients are percentage points per 100 mobile subscriptions; "
        "lines show 95 percent CIs."
    )

    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
        '<rect width="100%" height="100%" fill="#FFFFFF"/>',
        f'<text x="{margin_left}" y="44" font-family="Arial, sans-serif" font-size="25" font-weight="700" fill="{COLORS["text"]}">{esc(title)}</text>',
        f'<text x="{margin_left}" y="73" font-family="Arial, sans-serif" font-size="14" fill="{COLORS["muted"]}">{esc(subtitle)}</text>',
    ]

    for age_group in age_groups:
        y = y_map(age_group, "female")
        parts.append(
            f'<line x1="{margin_left}" y1="{y:.2f}" x2="{width - margin_right}" y2="{y:.2f}" stroke="{COLORS["grid"]}" stroke-width="1"/>'
        )
        parts.append(
            f'<text x="{margin_left - 14}" y="{y + 5:.2f}" text-anchor="end" font-family="Arial, sans-serif" font-size="13" fill="{COLORS["text"]}">{esc(AGE_LABELS[age_group])}</text>'
        )

    for tick in x_values:
        x = x_map(tick)
        stroke = COLORS["axis"] if abs(tick) < 1e-10 else "#EFEFEF"
        width_tick = 1.6 if abs(tick) < 1e-10 else 1
        dash = ' stroke-dasharray="5,5"' if abs(tick) < 1e-10 else ""
        parts.append(
            f'<line x1="{x:.2f}" y1="{margin_top - 18}" x2="{x:.2f}" y2="{height - margin_bottom + 12}" stroke="{stroke}" stroke-width="{width_tick}"{dash}/>'
        )
        parts.append(
            f'<text x="{x:.2f}" y="{height - margin_bottom + 38}" text-anchor="middle" font-family="Arial, sans-serif" font-size="13" fill="{COLORS["muted"]}">{fmt(tick, 2)}</text>'
        )

    parts.append(
        f'<line x1="{margin_left}" y1="{height - margin_bottom + 12}" x2="{width - margin_right}" y2="{height - margin_bottom + 12}" stroke="{COLORS["axis"]}" stroke-width="1.4"/>'
    )
    parts.append(
        f'<text x="{margin_left + plot_w / 2:.2f}" y="{height - 24}" text-anchor="middle" font-family="Arial, sans-serif" font-size="14" fill="{COLORS["axis"]}">Coefficient, percentage points per 100 mobile subscriptions</text>'
    )
    parts.append(
        f'<text transform="translate(28,{margin_top + plot_h / 2:.2f}) rotate(-90)" text-anchor="middle" font-family="Arial, sans-serif" font-size="14" fill="{COLORS["axis"]}">Age group</text>'
    )

    for sex in ["both", "female", "male"]:
        for age_group in age_groups:
            match = [
                row
                for row in rows
                if row["outcome"] == outcome
                and row["window"] == window
                and row["sex"] == sex
                and row["age_group"] == age_group
            ]
            if not match:
                continue
            row = match[0]
            y = y_map(age_group, sex)
            x_low = x_map(row["ci95_low_mobile_per100"])
            x_high = x_map(row["ci95_high_mobile_per100"])
            x = x_map(row["beta_mobile_per100"])
            color = COLORS[sex]
            significant = row["p_mobile"] < 0.05
            parts.append(
                f'<line x1="{x_low:.2f}" y1="{y:.2f}" x2="{x_high:.2f}" y2="{y:.2f}" stroke="{color}" stroke-width="2.2" stroke-linecap="round" opacity="0.82"/>'
            )
            parts.append(
                f'<line x1="{x_low:.2f}" y1="{y - 5:.2f}" x2="{x_low:.2f}" y2="{y + 5:.2f}" stroke="{color}" stroke-width="1.7" opacity="0.82"/>'
            )
            parts.append(
                f'<line x1="{x_high:.2f}" y1="{y - 5:.2f}" x2="{x_high:.2f}" y2="{y + 5:.2f}" stroke="{color}" stroke-width="1.7" opacity="0.82"/>'
            )
            if significant:
                parts.append(f'<circle cx="{x:.2f}" cy="{y:.2f}" r="5.2" fill="{color}" stroke="#FFFFFF" stroke-width="1.2"/>')
            else:
                parts.append(f'<circle cx="{x:.2f}" cy="{y:.2f}" r="5.0" fill="#FFFFFF" stroke="{color}" stroke-width="2"/>')

    legend_x = width - margin_right + 40
    legend_y = margin_top
    parts.append(
        f'<text x="{legend_x}" y="{legend_y - 18}" font-family="Arial, sans-serif" font-size="13" font-weight="700" fill="{COLORS["text"]}">Sex group</text>'
    )
    for i, sex in enumerate(["both", "female", "male"]):
        y = legend_y + i * 28
        parts.append(f'<circle cx="{legend_x + 7}" cy="{y}" r="5.2" fill="{COLORS[sex]}" stroke="#FFFFFF" stroke-width="1.2"/>')
        parts.append(
            f'<text x="{legend_x + 22}" y="{y + 5}" font-family="Arial, sans-serif" font-size="13" fill="{COLORS["text"]}">{esc(SEX_LABELS[sex])}</text>'
        )

    note_y = legend_y + 112
    parts.append(
        f'<text x="{legend_x}" y="{note_y}" font-family="Arial, sans-serif" font-size="12" fill="{COLORS["muted"]}">Filled circles: p &lt; 0.05</text>'
    )
    parts.append(
        f'<text x="{legend_x}" y="{note_y + 20}" font-family="Arial, sans-serif" font-size="12" fill="{COLORS["muted"]}">Open circles: p >= 0.05</text>'
    )
    parts.append(
        f'<text x="{width - 32}" y="{height - 20}" text-anchor="end" font-family="Arial, sans-serif" font-size="11" fill="#777777">Source: TWFE_003 regression exports.</text>'
    )
    parts.append("</svg>")

    path.write_text("\n".join(parts), encoding="utf-8")


def main() -> None:
    if not INPUT_CSV.exists():
        raise FileNotFoundError(f"Missing TWFE_003 plot data: {INPUT_CSV}")

    FIGURES.mkdir(parents=True, exist_ok=True)
    FIGURE_DATA.mkdir(parents=True, exist_ok=True)
    LOGS.mkdir(parents=True, exist_ok=True)

    rows = load_rows()
    profile_rows: list[dict] = []
    for outcome, age_groups in AGE_PROFILE.items():
        for row in rows:
            if row["outcome"] == outcome and row["age_group"] in age_groups:
                out = dict(row)
                out["age_order"] = age_groups.index(row["age_group"])
                out["age_label"] = AGE_LABELS[row["age_group"]]
                profile_rows.append(out)

    write_plot_data(profile_rows)

    figures = [
        ("depression", "era_2000_2019", "fig_08_twfe003_depression_age_sex_coefficients_2000_2019.svg"),
        ("depression", "era_2005_2019", "fig_09_twfe003_depression_age_sex_coefficients_2005_2019.svg"),
        ("anxiety", "era_2000_2019", "fig_10_twfe003_anxiety_age_sex_coefficients_2000_2019.svg"),
        ("anxiety", "era_2005_2019", "fig_11_twfe003_anxiety_age_sex_coefficients_2005_2019.svg"),
    ]

    created: list[str] = []
    for outcome, window, filename in figures:
        path = FIGURES / filename
        draw_coefficient_plot(path, rows, outcome, window)
        created.append(filename)

    report = [
        "# TWFE_003 Coefficient Plots",
        "",
        "Created coefficient plots from `outputs/tables/twfe_003_age_sex_mobile_plot_data.csv`.",
        "",
        "Plot choices:",
        "",
        "- Coefficients are scaled as percentage points per 100 mobile cellular subscriptions per 100 people.",
        "- Error bars are 95 percent confidence intervals.",
        "- Filled circles indicate p < 0.05; open circles indicate p >= 0.05.",
        "- Plots use non-overlapping age profiles where possible.",
        "- Depression excludes overlapping aggregate age groups `5_14`, `10_19`, `10_24`, `50_54`, and `all_ages` from the age-profile figures.",
        "- Anxiety excludes `under_70` and `all_ages` from the age-profile figures.",
        "",
        "Figures:",
        "",
    ]
    report.extend([f"- `{name}`" for name in created])
    report.extend(
        [
            "",
            "Plot data:",
            "",
            f"- `{PLOT_DATA_CSV.relative_to(PROJECT)}`",
        ]
    )
    REPORT_MD.write_text("\n".join(report) + "\n", encoding="utf-8")

    summary = {
        "input": str(INPUT_CSV.relative_to(PROJECT)),
        "profile_rows": len(profile_rows),
        "figures": created,
        "plot_data": str(PLOT_DATA_CSV.relative_to(PROJECT)),
        "report": str(REPORT_MD.relative_to(PROJECT)),
    }
    SUMMARY_JSON.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
