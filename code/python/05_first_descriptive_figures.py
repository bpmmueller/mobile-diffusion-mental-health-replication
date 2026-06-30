"""Create first descriptive figures from the merged long panel.

Run from the project root:

    python code/python/05_first_descriptive_figures.py

The script writes SVG figures and CSV files containing the plotted data. It
does not create treatment timing, interpolation rules, regression samples, or
estimates.
"""

from __future__ import annotations

import html
import json
import math
from pathlib import Path
from typing import Iterable, List, Optional

import numpy as np
import pandas as pd


PROJECT = Path(__file__).resolve().parents[2]
ANALYSIS = PROJECT / "data" / "analysis"
FIGURES = PROJECT / "outputs" / "figures"
FIGURE_DATA = FIGURES / "figure_data"
LOGS = PROJECT / "outputs" / "logs"

PANEL_CSV = ANALYSIS / "analysis_panel_long.csv"

SUMMARY_JSON = LOGS / "05_first_descriptive_figures_summary.json"
REPORT_MD = FIGURES / "first_descriptive_figures_report.md"

PANEL_COLUMNS = [
    "year",
    "iso3",
    "canonical_country",
    "sex_std",
    "age_std",
    "cause_std",
    "measure_std",
    "val",
    "mobile_cell_subs_per100",
    "internet_users_pct",
    "fixed_broadband_subs_per100",
]

COLORS = {
    "blue": "#2F5D8C",
    "red": "#B64A4A",
    "green": "#3E7A58",
    "gold": "#A6782A",
    "purple": "#6D5A8D",
    "teal": "#2F7F89",
    "gray": "#6A6A6A",
    "light_blue": "#B7CDE5",
}


def esc(value: object) -> str:
    return html.escape(str(value), quote=True)


def fmt(value: object, digits: int = 2) -> str:
    if value is None or pd.isna(value):
        return ""
    value = float(value)
    if abs(value - round(value)) < 10 ** (-(digits + 1)):
        return str(int(round(value)))
    return f"{value:.{digits}f}".rstrip("0").rstrip(".")


def nice_step(span: float, target_ticks: int = 5) -> float:
    if span <= 0 or math.isnan(span):
        return 1.0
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


def y_ticks(y_min: float, y_max: float) -> List[float]:
    step = nice_step(y_max - y_min)
    start = math.floor(y_min / step) * step
    end = math.ceil(y_max / step) * step
    values = []
    value = start
    while value <= end + step / 2:
        values.append(round(value, 8))
        value += step
    return values


def path_points(df: pd.DataFrame, x_col: str, y_col: str, x_map, y_map) -> str:
    clean = df[[x_col, y_col]].dropna().sort_values(x_col)
    points = [f"{x_map(row[x_col]):.2f},{y_map(row[y_col]):.2f}" for _, row in clean.iterrows()]
    return " ".join(points)


def draw_line_chart(
    path: Path,
    data: pd.DataFrame,
    series: List[dict],
    title: str,
    subtitle: str,
    y_label: str,
    y_min: Optional[float] = None,
    y_max: Optional[float] = None,
    ribbon: Optional[dict] = None,
    x_ref: Optional[List[tuple[int, str]]] = None,
    width: int = 1120,
    height: int = 720,
) -> None:
    x_min = int(data["year"].min())
    x_max = int(data["year"].max())

    y_values: List[float] = []
    for spec in series:
        y_values.extend(data[spec["y"]].dropna().astype(float).tolist())
    if ribbon:
        y_values.extend(data[ribbon["lower"]].dropna().astype(float).tolist())
        y_values.extend(data[ribbon["upper"]].dropna().astype(float).tolist())
    if not y_values:
        raise ValueError(f"No y values for {path}")

    raw_min = min(y_values)
    raw_max = max(y_values)
    if y_min is None:
        y_min = 0 if raw_min >= 0 else raw_min
    if y_max is None:
        padding = max((raw_max - y_min) * 0.08, 0.5)
        y_max = raw_max + padding
    ticks = y_ticks(y_min, y_max)
    y_min = min(ticks)
    y_max = max(ticks)

    margin_left = 92
    margin_right = 42
    margin_top = 118
    margin_bottom = 84
    plot_w = width - margin_left - margin_right
    plot_h = height - margin_top - margin_bottom

    def x_map(year: float) -> float:
        return margin_left + (float(year) - x_min) / (x_max - x_min) * plot_w

    def y_map(value: float) -> float:
        return margin_top + (y_max - float(value)) / (y_max - y_min) * plot_h

    x_ticks = [year for year in range(x_min, x_max + 1) if (year - x_min) % 5 == 0]
    if x_max not in x_ticks:
        x_ticks.append(x_max)

    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
        '<rect width="100%" height="100%" fill="#FFFFFF"/>',
        f'<text x="{margin_left}" y="48" font-family="Arial, sans-serif" font-size="26" font-weight="700" fill="#222222">{esc(title)}</text>',
        f'<text x="{margin_left}" y="78" font-family="Arial, sans-serif" font-size="15" fill="#555555">{esc(subtitle)}</text>',
    ]

    for tick in ticks:
        y = y_map(tick)
        parts.append(f'<line x1="{margin_left}" y1="{y:.2f}" x2="{width - margin_right}" y2="{y:.2f}" stroke="#E6E6E6" stroke-width="1"/>')
        parts.append(f'<text x="{margin_left - 12}" y="{y + 5:.2f}" text-anchor="end" font-family="Arial, sans-serif" font-size="13" fill="#555555">{fmt(tick)}</text>')

    for tick in x_ticks:
        x = x_map(tick)
        parts.append(f'<line x1="{x:.2f}" y1="{margin_top}" x2="{x:.2f}" y2="{height - margin_bottom}" stroke="#F1F1F1" stroke-width="1"/>')
        parts.append(f'<text x="{x:.2f}" y="{height - margin_bottom + 28}" text-anchor="middle" font-family="Arial, sans-serif" font-size="13" fill="#555555">{tick}</text>')

    if x_ref:
        for year, label in x_ref:
            if x_min <= year <= x_max:
                x = x_map(year)
                parts.append(f'<line x1="{x:.2f}" y1="{margin_top}" x2="{x:.2f}" y2="{height - margin_bottom}" stroke="#777777" stroke-width="1.2" stroke-dasharray="5,5"/>')
                parts.append(f'<text x="{x + 8:.2f}" y="{margin_top + 18}" font-family="Arial, sans-serif" font-size="12" fill="#555555">{esc(label)}</text>')

    parts.append(f'<line x1="{margin_left}" y1="{height - margin_bottom}" x2="{width - margin_right}" y2="{height - margin_bottom}" stroke="#333333" stroke-width="1.4"/>')
    parts.append(f'<line x1="{margin_left}" y1="{margin_top}" x2="{margin_left}" y2="{height - margin_bottom}" stroke="#333333" stroke-width="1.4"/>')
    parts.append(f'<text x="{width / 2:.2f}" y="{height - 22}" text-anchor="middle" font-family="Arial, sans-serif" font-size="14" fill="#333333">Year</text>')
    parts.append(f'<text transform="translate(24,{margin_top + plot_h / 2:.2f}) rotate(-90)" text-anchor="middle" font-family="Arial, sans-serif" font-size="14" fill="#333333">{esc(y_label)}</text>')

    if ribbon:
        lower = data[["year", ribbon["lower"]]].dropna().sort_values("year")
        upper = data[["year", ribbon["upper"]]].dropna().sort_values("year", ascending=False)
        polygon_points = [
            f"{x_map(row['year']):.2f},{y_map(row[ribbon['lower']]):.2f}" for _, row in lower.iterrows()
        ] + [
            f"{x_map(row['year']):.2f},{y_map(row[ribbon['upper']]):.2f}" for _, row in upper.iterrows()
        ]
        parts.append(
            f'<polygon points="{" ".join(polygon_points)}" fill="{ribbon.get("fill", COLORS["light_blue"])}" opacity="{ribbon.get("opacity", 0.45)}" stroke="none"/>'
        )

    for spec in series:
        points = path_points(data, "year", spec["y"], x_map, y_map)
        dash = f' stroke-dasharray="{spec["dash"]}"' if spec.get("dash") else ""
        parts.append(f'<polyline points="{points}" fill="none" stroke="{spec["color"]}" stroke-width="{spec.get("width", 3)}" stroke-linejoin="round" stroke-linecap="round"{dash}/>')

    legend_x = width - margin_right - 280
    legend_y = margin_top - 32
    legend_step = 24
    for i, spec in enumerate(series):
        y = legend_y + i * legend_step
        dash = f' stroke-dasharray="{spec["dash"]}"' if spec.get("dash") else ""
        parts.append(f'<line x1="{legend_x}" y1="{y}" x2="{legend_x + 32}" y2="{y}" stroke="{spec["color"]}" stroke-width="3" stroke-linecap="round"{dash}/>')
        parts.append(f'<text x="{legend_x + 42}" y="{y + 5}" font-family="Arial, sans-serif" font-size="13" fill="#333333">{esc(spec["label"])}</text>')

    parts.append(f'<text x="{width - margin_right}" y="{height - 20}" text-anchor="end" font-family="Arial, sans-serif" font-size="11" fill="#777777">Source: GBD, ICT, and World Bank cleaned panel. Descriptive only.</text>')
    parts.append("</svg>")
    path.write_text("\n".join(parts), encoding="utf-8")


def load_panel() -> pd.DataFrame:
    panel = pd.read_csv(PANEL_CSV, usecols=PANEL_COLUMNS)
    for column in [
        "year",
        "val",
        "mobile_cell_subs_per100",
        "internet_users_pct",
        "fixed_broadband_subs_per100",
    ]:
        panel[column] = pd.to_numeric(panel[column], errors="coerce")
    return panel


def make_country_year(panel: pd.DataFrame) -> pd.DataFrame:
    cols = [
        "iso3",
        "canonical_country",
        "year",
        "mobile_cell_subs_per100",
        "internet_users_pct",
        "fixed_broadband_subs_per100",
    ]
    return panel[cols].drop_duplicates(["iso3", "year"]).copy()


def exposure_summary(country_year: pd.DataFrame, variable: str) -> pd.DataFrame:
    rows = []
    for year, group in country_year.groupby("year"):
        values = group[variable].dropna()
        if values.empty:
            rows.append(
                {
                    "year": int(year),
                    "n_countries": 0,
                    "mean": np.nan,
                    "median": np.nan,
                    "p10": np.nan,
                    "p90": np.nan,
                }
            )
            continue
        rows.append(
            {
                "year": int(year),
                "n_countries": int(values.shape[0]),
                "mean": float(values.mean()),
                "median": float(values.median()),
                "p10": float(values.quantile(0.10)),
                "p90": float(values.quantile(0.90)),
            }
        )
    return pd.DataFrame(rows).sort_values("year")


def outcome_mean(panel: pd.DataFrame, cause: str, measure: str, age: str, sex: str) -> pd.DataFrame:
    subset = panel[
        panel["cause_std"].eq(cause)
        & panel["measure_std"].eq(measure)
        & panel["age_std"].eq(age)
        & panel["sex_std"].eq(sex)
    ].copy()
    subset["value_pct"] = subset["val"] * 100
    return (
        subset.groupby("year", dropna=False)
        .agg(n_countries=("iso3", "nunique"), mean_pct=("value_pct", "mean"), median_pct=("value_pct", "median"))
        .reset_index()
        .sort_values("year")
    )


def merge_series(series_frames: List[tuple[str, pd.DataFrame, str]]) -> pd.DataFrame:
    result: Optional[pd.DataFrame] = None
    for prefix, frame, value_col in series_frames:
        temp = frame[["year", "n_countries", value_col]].rename(
            columns={"n_countries": f"{prefix}_n_countries", value_col: prefix}
        )
        result = temp if result is None else result.merge(temp, on="year", how="outer")
    if result is None:
        return pd.DataFrame()
    return result.sort_values("year")


def indexed_to_base(frame: pd.DataFrame, value_col: str, base_year: int = 1990) -> pd.DataFrame:
    out = frame.copy()
    base = out.loc[out["year"].eq(base_year), value_col]
    if base.empty or pd.isna(base.iloc[0]) or base.iloc[0] == 0:
        out[f"{value_col}_index_{base_year}"] = np.nan
    else:
        out[f"{value_col}_index_{base_year}"] = out[value_col] / base.iloc[0] * 100
    return out


def write_data(df: pd.DataFrame, filename: str) -> Path:
    path = FIGURE_DATA / filename
    df.to_csv(path, index=False, encoding="utf-8")
    return path


def make_figures(panel: pd.DataFrame) -> dict:
    country_year = make_country_year(panel)
    outputs = {"figures": {}, "data": {}}
    x_ref = [(2012, "2012 reference")]

    mobile = exposure_summary(country_year, "mobile_cell_subs_per100")
    outputs["data"]["fig_01_mobile_diffusion_summary"] = str(write_data(mobile, "fig_01_mobile_diffusion_summary_data.csv"))
    fig1 = FIGURES / "fig_01_mobile_diffusion_summary.svg"
    draw_line_chart(
        fig1,
        mobile,
        [
            {"label": "Mean", "y": "mean", "color": COLORS["blue"], "width": 3.4},
            {"label": "Median", "y": "median", "color": COLORS["red"], "width": 3.0},
        ],
        "Mobile cellular subscriptions per 100 people",
        "Unweighted cross-country distribution, 1990-2021",
        "Subscriptions per 100 people",
        y_min=0,
        ribbon={"lower": "p10", "upper": "p90", "fill": COLORS["light_blue"], "opacity": 0.42},
        x_ref=x_ref,
    )
    outputs["figures"]["fig_01_mobile_diffusion_summary"] = str(fig1)

    medians = pd.DataFrame({"year": sorted(country_year["year"].dropna().unique().astype(int))})
    for variable, output_name in [
        ("mobile_cell_subs_per100", "median_mobile_subs_per100"),
        ("internet_users_pct", "median_internet_users_pct"),
        ("fixed_broadband_subs_per100", "median_fixed_broadband_subs_per100"),
    ]:
        summary = exposure_summary(country_year, variable)
        medians = medians.merge(summary[["year", "median"]].rename(columns={"median": output_name}), on="year", how="left")
    outputs["data"]["fig_02_technology_adoption_medians"] = str(write_data(medians, "fig_02_technology_adoption_medians_data.csv"))
    fig2 = FIGURES / "fig_02_technology_adoption_medians.svg"
    draw_line_chart(
        fig2,
        medians,
        [
            {"label": "Mobile subscriptions", "y": "median_mobile_subs_per100", "color": COLORS["blue"]},
            {"label": "Internet users", "y": "median_internet_users_pct", "color": COLORS["green"]},
            {"label": "Fixed broadband", "y": "median_fixed_broadband_subs_per100", "color": COLORS["gold"]},
        ],
        "Median technology adoption across countries",
        "Mobile subscriptions per 100, internet users percent, fixed broadband per 100",
        "Median value",
        y_min=0,
        x_ref=x_ref,
    )
    outputs["figures"]["fig_02_technology_adoption_medians"] = str(fig2)

    anxiety_all = outcome_mean(panel, "anxiety", "prevalence", "all_ages", "both")
    depression_all = outcome_mean(panel, "depression", "prevalence", "all_ages", "both")
    primary_all = merge_series(
        [
            ("anxiety_prevalence_all_ages", anxiety_all, "mean_pct"),
            ("depression_prevalence_all_ages", depression_all, "mean_pct"),
        ]
    )
    outputs["data"]["fig_03_primary_all_ages_prevalence"] = str(write_data(primary_all, "fig_03_primary_all_ages_prevalence_data.csv"))
    fig3 = FIGURES / "fig_03_primary_all_ages_prevalence.svg"
    draw_line_chart(
        fig3,
        primary_all,
        [
            {"label": "Anxiety prevalence", "y": "anxiety_prevalence_all_ages", "color": COLORS["blue"]},
            {"label": "Depression prevalence", "y": "depression_prevalence_all_ages", "color": COLORS["red"]},
        ],
        "Primary mental-health outcomes, all ages",
        "Unweighted cross-country mean prevalence, both sexes",
        "Percent of population",
        y_min=0,
        x_ref=x_ref,
    )
    outputs["figures"]["fig_03_primary_all_ages_prevalence"] = str(fig3)

    youth_ages = ["10_14", "15_19", "20_24"]
    anxiety_youth_frames = [(f"age_{age}", outcome_mean(panel, "anxiety", "prevalence", age, "both"), "mean_pct") for age in youth_ages]
    anxiety_youth = merge_series(anxiety_youth_frames)
    outputs["data"]["fig_04_anxiety_youth_age_trends"] = str(write_data(anxiety_youth, "fig_04_anxiety_youth_age_trends_data.csv"))
    fig4 = FIGURES / "fig_04_anxiety_youth_age_trends.svg"
    draw_line_chart(
        fig4,
        anxiety_youth,
        [
            {"label": "Age 10-14", "y": "age_10_14", "color": COLORS["green"]},
            {"label": "Age 15-19", "y": "age_15_19", "color": COLORS["blue"]},
            {"label": "Age 20-24", "y": "age_20_24", "color": COLORS["purple"]},
        ],
        "Anxiety prevalence for selected youth age groups",
        "Unweighted cross-country mean, both sexes",
        "Percent of population",
        y_min=0,
        x_ref=x_ref,
    )
    outputs["figures"]["fig_04_anxiety_youth_age_trends"] = str(fig4)

    depression_youth_frames = [(f"age_{age}", outcome_mean(panel, "depression", "prevalence", age, "both"), "mean_pct") for age in youth_ages]
    depression_youth = merge_series(depression_youth_frames)
    outputs["data"]["fig_05_depression_youth_age_trends"] = str(write_data(depression_youth, "fig_05_depression_youth_age_trends_data.csv"))
    fig5 = FIGURES / "fig_05_depression_youth_age_trends.svg"
    draw_line_chart(
        fig5,
        depression_youth,
        [
            {"label": "Age 10-14", "y": "age_10_14", "color": COLORS["green"]},
            {"label": "Age 15-19", "y": "age_15_19", "color": COLORS["blue"]},
            {"label": "Age 20-24", "y": "age_20_24", "color": COLORS["purple"]},
        ],
        "Depression prevalence for selected youth age groups",
        "Unweighted cross-country mean, both sexes",
        "Percent of population",
        y_min=0,
        x_ref=x_ref,
    )
    outputs["figures"]["fig_05_depression_youth_age_trends"] = str(fig5)

    by_sex_frames = [
        ("anxiety_female", outcome_mean(panel, "anxiety", "prevalence", "15_19", "female"), "mean_pct"),
        ("anxiety_male", outcome_mean(panel, "anxiety", "prevalence", "15_19", "male"), "mean_pct"),
        ("depression_female", outcome_mean(panel, "depression", "prevalence", "15_19", "female"), "mean_pct"),
        ("depression_male", outcome_mean(panel, "depression", "prevalence", "15_19", "male"), "mean_pct"),
    ]
    by_sex = merge_series(by_sex_frames)
    outputs["data"]["fig_06_primary_15_19_by_sex"] = str(write_data(by_sex, "fig_06_primary_15_19_by_sex_data.csv"))
    fig6 = FIGURES / "fig_06_primary_15_19_by_sex.svg"
    draw_line_chart(
        fig6,
        by_sex,
        [
            {"label": "Anxiety, female", "y": "anxiety_female", "color": COLORS["blue"]},
            {"label": "Anxiety, male", "y": "anxiety_male", "color": COLORS["blue"], "dash": "8,5"},
            {"label": "Depression, female", "y": "depression_female", "color": COLORS["red"]},
            {"label": "Depression, male", "y": "depression_male", "color": COLORS["red"], "dash": "8,5"},
        ],
        "Primary prevalence for ages 15-19 by sex",
        "Unweighted cross-country mean prevalence",
        "Percent of population",
        y_min=0,
        x_ref=x_ref,
    )
    outputs["figures"]["fig_06_primary_15_19_by_sex"] = str(fig6)

    schizophrenia = outcome_mean(panel, "schizophrenia", "prevalence", "all_ages", "both")
    injuries = outcome_mean(panel, "unintentional_injuries", "prevalence", "all_ages", "both")
    schizophrenia = indexed_to_base(schizophrenia, "mean_pct", 1990)
    injuries = indexed_to_base(injuries, "mean_pct", 1990)
    placebo = merge_series(
        [
            ("schizophrenia_index", schizophrenia, "mean_pct_index_1990"),
            ("unintentional_injuries_index", injuries, "mean_pct_index_1990"),
        ]
    )
    outputs["data"]["fig_07_placebo_all_ages_index"] = str(write_data(placebo, "fig_07_placebo_all_ages_index_data.csv"))
    fig7 = FIGURES / "fig_07_placebo_all_ages_index.svg"
    draw_line_chart(
        fig7,
        placebo,
        [
            {"label": "Schizophrenia", "y": "schizophrenia_index", "color": COLORS["gray"]},
            {"label": "Unintentional injuries", "y": "unintentional_injuries_index", "color": COLORS["teal"]},
        ],
        "Placebo outcome prevalence, all ages",
        "Unweighted cross-country mean prevalence indexed to 1990 = 100",
        "Index, 1990 = 100",
        x_ref=x_ref,
    )
    outputs["figures"]["fig_07_placebo_all_ages_index"] = str(fig7)

    return outputs


def write_report(outputs: dict) -> None:
    rows = [
        ("1", "Mobile diffusion summary", outputs["figures"]["fig_01_mobile_diffusion_summary"], outputs["data"]["fig_01_mobile_diffusion_summary"]),
        ("2", "Technology adoption medians", outputs["figures"]["fig_02_technology_adoption_medians"], outputs["data"]["fig_02_technology_adoption_medians"]),
        ("3", "Primary all-age prevalence", outputs["figures"]["fig_03_primary_all_ages_prevalence"], outputs["data"]["fig_03_primary_all_ages_prevalence"]),
        ("4", "Anxiety youth age trends", outputs["figures"]["fig_04_anxiety_youth_age_trends"], outputs["data"]["fig_04_anxiety_youth_age_trends"]),
        ("5", "Depression youth age trends", outputs["figures"]["fig_05_depression_youth_age_trends"], outputs["data"]["fig_05_depression_youth_age_trends"]),
        ("6", "Primary ages 15-19 by sex", outputs["figures"]["fig_06_primary_15_19_by_sex"], outputs["data"]["fig_06_primary_15_19_by_sex"]),
        ("7", "Placebo all-age prevalence index", outputs["figures"]["fig_07_placebo_all_ages_index"], outputs["data"]["fig_07_placebo_all_ages_index"]),
    ]
    lines = [
        "# First Descriptive Figures",
        "",
        "Created: 2026-06-16",
        "",
        "These figures are descriptive summaries from the merged long panel. They do not define treatment timing, regression samples, or causal estimates.",
        "",
        "| Figure | Description | SVG | Data |",
        "|---|---|---|---|",
    ]
    for number, description, figure, data in rows:
        fig_path = Path(figure)
        data_path = Path(data)
        lines.append(f"| {number} | {description} | `{fig_path.name}` | `{data_path.name}` |")
    lines.extend(
        [
            "",
            "Common choices:",
            "",
            "- GBD percent values are plotted as percentage points using `val * 100`.",
            "- Outcome trend figures use unweighted cross-country means.",
            "- Technology adoption figure 1 uses cross-country mean, median, and 10th-90th percentile range.",
            "- A 2012 vertical reference line is included for orientation only.",
        ]
    )
    REPORT_MD.write_text("\n".join(lines), encoding="utf-8")


def main() -> None:
    FIGURES.mkdir(parents=True, exist_ok=True)
    FIGURE_DATA.mkdir(parents=True, exist_ok=True)
    LOGS.mkdir(parents=True, exist_ok=True)

    print("Reading merged panel...", flush=True)
    panel = load_panel()
    print("Creating descriptive figures...", flush=True)
    outputs = make_figures(panel)
    write_report(outputs)

    summary = {
        "outputs": {
            "report": str(REPORT_MD),
            **outputs,
        },
        "figures_created": len(outputs["figures"]),
        "figure_data_files_created": len(outputs["data"]),
        "notes": [
            "Figures are descriptive and pre-regression.",
            "GBD percent values are plotted as val * 100 percentage points.",
            "No treatment thresholds, treatment cohorts, interpolation, or estimates are created.",
        ],
    }
    SUMMARY_JSON.write_text(json.dumps(summary, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
