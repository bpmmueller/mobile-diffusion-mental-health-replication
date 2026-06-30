"""Create paper-facing DID_021 cohort-landscape figures and tables.

Run from the project root with the bundled Python runtime, for example:

    python code/python/12_paper_did021_figures_tables.py

The script reads already-estimated DID_021 CSV outputs. It does not run
regressions. Outputs are intended as draft paper exhibits and can be revised
as the manuscript structure settles.
"""

from __future__ import annotations

import csv
import html
import json
import math
from datetime import date
from pathlib import Path

import pandas as pd


PROJECT = Path(__file__).resolve().parents[2]
TABLES = PROJECT / "outputs" / "tables"
FIGURES = PROJECT / "outputs" / "figures"
FIGURE_DATA = FIGURES / "figure_data"
DOCS = PROJECT / "docs"
LOGS = PROJECT / "outputs" / "logs"

DID_CLEAN = TABLES / "did_021_cohort_landscape_clean.csv"
DID_CONTRASTS = TABLES / "did_021_cohort_landscape_contrasts.csv"

FIG_FEMALE_DEP = FIGURES / "paper_did021_female_depression_m75_cohort_landscape.svg"
DATA_FEMALE_DEP = FIGURE_DATA / "paper_did021_female_depression_m75_cohort_landscape_data.csv"
TABLE_FEMALE_DEP_CSV = TABLES / "paper_did021_female_depression_m75_cohort_table.csv"
TABLE_FEMALE_DEP_TEX = TABLES / "paper_did021_female_depression_m75_cohort_table.tex"
TABLE_CONTRASTS_CSV = TABLES / "paper_did021_post2010_pre2010_contrast_table.csv"
TABLE_CONTRASTS_TEX = TABLES / "paper_did021_post2010_pre2010_contrast_table.tex"
REPORT_MD = DOCS / "paper_did021_figures_tables.md"
SUMMARY_JSON = LOGS / "12_paper_did021_figures_tables_summary.json"

AGE_ORDER = ["20_24", "25_29", "30_34", "35_39"]
AGE_LABELS = {
    "20_24": "Ages 20-24",
    "25_29": "Ages 25-29",
    "30_34": "Ages 30-34",
    "35_39": "Ages 35-39",
}
SEX_ORDER = ["female", "both", "male"]
OUTCOME_ORDER = ["depression", "anxiety"]


def ensure_dirs() -> None:
    for path in [TABLES, FIGURES, FIGURE_DATA, DOCS, LOGS]:
        path.mkdir(parents=True, exist_ok=True)


def stars(p: float | None) -> str:
    if p is None or pd.isna(p):
        return ""
    if p < 0.01:
        return "***"
    if p < 0.05:
        return "**"
    if p < 0.10:
        return "*"
    return ""


def fmt_est_se(beta: float | None, se: float | None, p: float | None) -> str:
    if beta is None or pd.isna(beta):
        return ""
    suffix = stars(p)
    if se is None or pd.isna(se):
        return f"{beta:.3f}{suffix}"
    return f"{beta:.3f}{suffix} ({se:.3f})"


def tex_escape(text: str) -> str:
    return (
        str(text)
        .replace("\\", r"\textbackslash{}")
        .replace("&", r"\&")
        .replace("%", r"\%")
        .replace("$", r"\$")
        .replace("#", r"\#")
        .replace("_", r"\_")
        .replace("{", r"\{")
        .replace("}", r"\}")
    )


def tex_stars(p: float | None) -> str:
    s = stars(p)
    if not s:
        return ""
    return "$^{" + s + "}$"


def fmt_est_se_tex(beta: float | None, se: float | None, p: float | None) -> str:
    if beta is None or pd.isna(beta):
        return ""
    suffix = tex_stars(p)
    if se is None or pd.isna(se):
        return f"{beta:.3f}{suffix}"
    return f"{beta:.3f}{suffix} ({se:.3f})"


def tick_label(value: float) -> str:
    if abs(value) < 1e-9:
        return "0"
    return f"{value:.1f}"


def svg_text(
    x: float,
    y: float,
    text: str,
    *,
    size: int = 12,
    fill: str = "#222222",
    anchor: str = "start",
    weight: str = "400",
    rotate: float | None = None,
) -> str:
    transform = f' transform="rotate({rotate} {x:.1f} {y:.1f})"' if rotate is not None else ""
    return (
        f'<text x="{x:.1f}" y="{y:.1f}" text-anchor="{anchor}"'
        f'{transform} font-family="Arial, sans-serif" font-size="{size}"'
        f' font-weight="{weight}" fill="{fill}">{html.escape(str(text))}</text>'
    )


def svg_line(
    x1: float,
    y1: float,
    x2: float,
    y2: float,
    *,
    stroke: str = "#222222",
    width: float = 1.0,
    dash: str | None = None,
    opacity: float = 1.0,
) -> str:
    dash_attr = f' stroke-dasharray="{dash}"' if dash else ""
    return (
        f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}"'
        f' stroke="{stroke}" stroke-width="{width}" opacity="{opacity}"{dash_attr}/>'
    )


def svg_rect(
    x: float,
    y: float,
    w: float,
    h: float,
    *,
    fill: str = "none",
    stroke: str = "none",
    width: float = 1.0,
    opacity: float = 1.0,
) -> str:
    return (
        f'<rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}"'
        f' fill="{fill}" stroke="{stroke}" stroke-width="{width}" opacity="{opacity}"/>'
    )


def svg_circle(
    x: float,
    y: float,
    r: float,
    *,
    fill: str,
    stroke: str = "#FFFFFF",
    width: float = 1.0,
    opacity: float = 1.0,
) -> str:
    return (
        f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r:.1f}" fill="{fill}"'
        f' stroke="{stroke}" stroke-width="{width}" opacity="{opacity}"/>'
    )


def load_inputs() -> tuple[pd.DataFrame, pd.DataFrame]:
    clean = pd.read_csv(DID_CLEAN)
    contrasts = pd.read_csv(DID_CONTRASTS)
    numeric_cols = {
        "threshold",
        "age_start",
        "age_end",
        "cohort_period",
        "n_cohort_countries",
        "n_eff_first_att",
        "beta",
        "se",
        "p_value",
        "ci95_low",
        "ci95_high",
        "n_treated_countries_a",
        "n_treated_countries_b",
        "beta_diff",
        "se_diff",
    }
    for df in [clean, contrasts]:
        for col in numeric_cols.intersection(df.columns):
            df[col] = pd.to_numeric(df[col], errors="coerce")
    return clean, contrasts


def female_depression_m75(clean: pd.DataFrame) -> pd.DataFrame:
    out = clean[
        (clean["threshold"] == 75)
        & (clean["outcome"] == "depression")
        & (clean["sex"] == "female")
        & (clean["age_group"].isin(AGE_ORDER))
    ].copy()
    if out.empty:
        raise ValueError("No threshold-75 female depression DID_021 rows found.")
    out["age_group"] = pd.Categorical(out["age_group"], categories=AGE_ORDER, ordered=True)
    out["cohort_period"] = pd.to_numeric(out["cohort_period"], errors="coerce").astype(int)
    return out.sort_values(["age_group", "cohort_period"])


def draw_female_depression_svg(data: pd.DataFrame) -> None:
    width = 1120
    height = 760
    panel_w = 455
    panel_h = 230
    panel_positions = {
        "20_24": (90, 130),
        "25_29": (610, 130),
        "30_34": (90, 430),
        "35_39": (610, 430),
    }
    x_min, x_max = 2001.5, 2018.5
    y_min = math.floor(float(data["ci95_low"].min()) * 10) / 10 - 0.05
    y_max = math.ceil(float(data["ci95_high"].max()) * 10) / 10 + 0.05
    y_min = min(y_min, -0.85)
    y_max = max(y_max, 0.35)
    y_ticks = [-0.8, -0.6, -0.4, -0.2, 0.0, 0.2]
    x_ticks = [2002, 2004, 2006, 2008, 2010, 2012, 2014, 2016, 2018]

    def x_map(year: float, left: float) -> float:
        return left + (year - x_min) / (x_max - x_min) * panel_w

    def y_map(value: float, top: float) -> float:
        return top + panel_h - (value - y_min) / (y_max - y_min) * panel_h

    pre_color = "#2B6E70"
    post_color = "#B65A3C"
    ci_pre = "#7CA9AA"
    ci_post = "#D69B86"
    grid = "#E3E3E3"
    axis = "#555555"

    parts: list[str] = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
        '<rect width="100%" height="100%" fill="#FFFFFF"/>',
        svg_text(55, 42, "Female depression prevalence: cohort-specific effects by mobile-diffusion cohort", size=22, weight="700"),
        svg_text(55, 68, "DID_021, threshold 75 mobile subscriptions per 100 people; biennial panel; 95% confidence intervals", size=13, fill="#555555"),
        svg_rect(58, 88, 16, 9, fill=pre_color),
        svg_text(82, 98, "Pre-2010 cohorts", size=12, fill="#333333"),
        svg_rect(210, 88, 16, 9, fill=post_color),
        svg_text(234, 98, "2010 and later cohorts", size=12, fill="#333333"),
        svg_line(430, 93, 465, 93, stroke="#777777", width=1.5),
        svg_text(474, 98, "95% CI", size=12, fill="#333333"),
    ]

    for age in AGE_ORDER:
        left, top = panel_positions[age]
        panel = data[data["age_group"] == age]
        parts.append(svg_rect(left, top, panel_w, panel_h, fill="#FFFFFF", stroke="#BBBBBB", width=0.8))
        shade_x = x_map(2009.5, left)
        parts.append(svg_rect(shade_x, top, left + panel_w - shade_x, panel_h, fill="#F5F0EB", opacity=0.82))
        for tick in y_ticks:
            y = y_map(tick, top)
            parts.append(svg_line(left, y, left + panel_w, y, stroke=grid, width=0.8))
            parts.append(svg_text(left - 8, y + 4, tick_label(tick), size=10, fill="#555555", anchor="end"))
        zero_y = y_map(0.0, top)
        parts.append(svg_line(left, zero_y, left + panel_w, zero_y, stroke="#333333", width=1.2))
        for tick in x_ticks:
            x = x_map(tick, left)
            parts.append(svg_line(x, top + panel_h, x, top + panel_h + 4, stroke=axis, width=0.9))
            parts.append(svg_text(x, top + panel_h + 18, str(tick), size=9, fill="#555555", anchor="middle"))
        parts.append(svg_line(left, top + panel_h, left + panel_w, top + panel_h, stroke=axis, width=1.0))
        parts.append(svg_line(left, top, left, top + panel_h, stroke=axis, width=1.0))
        parts.append(svg_text(left + 8, top - 12, AGE_LABELS[age], size=14, weight="700", fill="#222222"))
        for _, row in panel.iterrows():
            year = float(row["cohort_period"])
            x = x_map(year, left)
            y = y_map(float(row["beta"]), top)
            lo = y_map(float(row["ci95_low"]), top)
            hi = y_map(float(row["ci95_high"]), top)
            is_post = year >= 2010
            color = post_color if is_post else pre_color
            ci_color = ci_post if is_post else ci_pre
            p = float(row["p_value"])
            r = 4.8 if p < 0.05 else 4.2 if p < 0.10 else 3.8
            stroke = "#222222" if p < 0.05 else "#FFFFFF"
            parts.append(svg_line(x, lo, x, hi, stroke=ci_color, width=2.1))
            parts.append(svg_line(x - 5, lo, x + 5, lo, stroke=ci_color, width=2.1))
            parts.append(svg_line(x - 5, hi, x + 5, hi, stroke=ci_color, width=2.1))
            parts.append(svg_circle(x, y, r, fill=color, stroke=stroke, width=1.0))

    parts.append(svg_text(28, 390, "ATT on GBD modeled depression prevalence (percentage points)", size=12, fill="#333333", anchor="middle", rotate=-90))
    parts.append(svg_text(width / 2, height - 42, "Treatment cohort year", size=12, fill="#333333", anchor="middle"))
    parts.append(svg_text(width - 55, height - 18, "Source: DID_021 Stata outputs. Negative values indicate lower modeled disorder burden.", size=11, fill="#666666", anchor="end"))
    parts.append("</svg>")
    FIG_FEMALE_DEP.write_text("\n".join(parts), encoding="utf-8")


def make_female_depression_table(data: pd.DataFrame) -> pd.DataFrame:
    rows = []
    for cohort, g in data.groupby("cohort_period", sort=True):
        row = {
            "cohort": f"G{int(cohort)}",
            "cohort_year": int(cohort),
            "treated_countries": int(g["n_cohort_countries"].max()),
            "effective_first_att_support": int(g["n_eff_first_att"].max()),
        }
        for age in AGE_ORDER:
            a = g[g["age_group"] == age]
            if a.empty:
                row[f"att_{age}"] = ""
                row[f"se_{age}"] = ""
                row[f"p_{age}"] = ""
                row[f"cell_{age}"] = ""
            else:
                r = a.iloc[0]
                row[f"att_{age}"] = float(r["beta"])
                row[f"se_{age}"] = float(r["se"])
                row[f"p_{age}"] = float(r["p_value"])
                row[f"cell_{age}"] = fmt_est_se(float(r["beta"]), float(r["se"]), float(r["p_value"]))
        rows.append(row)
    table = pd.DataFrame(rows)
    table.to_csv(TABLE_FEMALE_DEP_CSV, index=False, quoting=csv.QUOTE_MINIMAL)
    return table


def write_female_depression_tex(table: pd.DataFrame) -> None:
    lines = [
        r"\begin{table}[!htbp]\centering",
        r"\caption{Female depression prevalence: cohort-specific effects at the mobile-75 threshold}",
        r"\label{tab:did021_female_depression_m75}",
        r"\begin{tabular}{lrrrrrr}",
        r"\toprule",
        r"Cohort & Countries & Eff. support & Ages 20--24 & Ages 25--29 & Ages 30--34 & Ages 35--39 \\",
        r"\midrule",
    ]
    for _, row in table.iterrows():
        values = [
            tex_escape(row["cohort"]),
            str(int(row["treated_countries"])),
            str(int(row["effective_first_att_support"])),
        ]
        for age in AGE_ORDER:
            values.append(fmt_est_se_tex(row[f"att_{age}"], row[f"se_{age}"], row[f"p_{age}"]))
        lines.append(" & ".join(values) + r" \\")
    lines.extend(
        [
            r"\bottomrule",
            r"\end{tabular}",
            r"\begin{minipage}{0.94\linewidth}",
            r"\footnotesize Notes: Cells report cohort-specific ATT estimates from DID\_021 with standard errors in parentheses. The outcome is GBD modeled depression prevalence, in percentage points. The treatment cohort is the first biennial period in which mobile-cellular subscriptions reach at least 75 per 100 people under the DID\_021 rule. Eff. support reports the effective number of treated countries contributing to first post-treatment ATT support. $^{*}p<0.10$, $^{**}p<0.05$, $^{***}p<0.01$.",
            r"\end{minipage}",
            r"\end{table}",
            "",
        ]
    )
    TABLE_FEMALE_DEP_TEX.write_text("\n".join(lines), encoding="utf-8")


def make_contrast_table(contrasts: pd.DataFrame) -> pd.DataFrame:
    out = contrasts[
        (contrasts["threshold"] == 75)
        & (contrasts["contrast_id"] == "post2010_minus_pre2010")
        & (contrasts["age_group"].isin(AGE_ORDER))
        & (contrasts["outcome"].isin(OUTCOME_ORDER))
        & (contrasts["sex"].isin(SEX_ORDER))
    ].copy()
    if out.empty:
        raise ValueError("No threshold-75 post2010-minus-pre2010 DID_021 contrast rows found.")
    out["outcome"] = pd.Categorical(out["outcome"], categories=OUTCOME_ORDER, ordered=True)
    out["sex"] = pd.Categorical(out["sex"], categories=SEX_ORDER, ordered=True)
    out["age_group"] = pd.Categorical(out["age_group"], categories=AGE_ORDER, ordered=True)
    out = out.sort_values(["outcome", "sex", "age_group"])
    out["age_label"] = out["age_group"].map(AGE_LABELS).astype(str).str.replace("Ages ", "", regex=False)
    out["estimate_se"] = [
        fmt_est_se(beta, se, p)
        for beta, se, p in zip(out["beta_diff"], out["se_diff"], out["p_value"])
    ]
    keep = [
        "outcome",
        "sex",
        "age_group",
        "age_label",
        "n_treated_countries_a",
        "n_treated_countries_b",
        "beta_diff",
        "se_diff",
        "p_value",
        "ci95_low",
        "ci95_high",
        "estimate_se",
    ]
    out[keep].to_csv(TABLE_CONTRASTS_CSV, index=False, quoting=csv.QUOTE_MINIMAL)
    return out[keep].copy()


def write_contrast_tex(table: pd.DataFrame) -> None:
    lines = [
        r"\begin{table}[!htbp]\centering",
        r"\caption{DID\_021 post-2010 versus pre-2010 cohort contrasts at the mobile-75 threshold}",
        r"\label{tab:did021_post2010_pre2010_contrasts}",
        r"\begin{tabular}{lllrrrr}",
        r"\toprule",
        r"Outcome & Sex & Age & Estimate (s.e.) & Post countries & Pre countries & 95\% CI \\",
        r"\midrule",
    ]
    for _, row in table.iterrows():
        ci = f"[{row['ci95_low']:.3f}, {row['ci95_high']:.3f}]"
        values = [
            tex_escape(str(row["outcome"]).title()),
            tex_escape("both sexes" if row["sex"] == "both" else str(row["sex"])),
            tex_escape(row["age_label"]),
            fmt_est_se_tex(row["beta_diff"], row["se_diff"], row["p_value"]),
            str(int(row["n_treated_countries_a"])),
            str(int(row["n_treated_countries_b"])),
            ci,
        ]
        lines.append(" & ".join(values) + r" \\")
    lines.extend(
        [
            r"\bottomrule",
            r"\end{tabular}",
            r"\begin{minipage}{0.96\linewidth}",
            r"\footnotesize Notes: The contrast is the country-weighted average effect for cohorts first treated in 2010 or later minus the country-weighted average effect for cohorts first treated before 2010 from DID\_021. Positive values indicate more positive estimated post-threshold effects in post-2010 cohorts relative to the corresponding pre-2010 cohort average, not higher absolute prevalence levels. The outcome is measured in percentage points. $^{*}p<0.10$, $^{**}p<0.05$, $^{***}p<0.01$.",
            r"\end{minipage}",
            r"\end{table}",
            "",
        ]
    )
    TABLE_CONTRASTS_TEX.write_text("\n".join(lines), encoding="utf-8")


def write_report(female_data: pd.DataFrame, contrast_table: pd.DataFrame) -> None:
    sig_g2012 = female_data[
        (female_data["cohort_period"] == 2012) & (female_data["p_value"] < 0.05)
    ]["age_group"].astype(str).tolist()
    post_contrasts = contrast_table[
        (contrast_table["outcome"] == "depression") & (contrast_table["sex"] == "female")
    ]
    dep_female_all_sig = bool((post_contrasts["p_value"] < 0.01).all())
    lines = [
        "# Paper DID_021 Figures And Tables",
        "",
        f"Created: {date.today().isoformat()}",
        "",
        "## Outputs",
        "",
        f"- Main figure: `outputs/figures/{FIG_FEMALE_DEP.name}`",
        f"- Figure data: `outputs/figures/figure_data/{DATA_FEMALE_DEP.name}`",
        f"- Female-depression cohort table CSV: `outputs/tables/{TABLE_FEMALE_DEP_CSV.name}`",
        f"- Female-depression cohort table LaTeX: `outputs/tables/{TABLE_FEMALE_DEP_TEX.name}`",
        f"- Post-2010/pre-2010 contrast table CSV: `outputs/tables/{TABLE_CONTRASTS_CSV.name}`",
        f"- Post-2010/pre-2010 contrast table LaTeX: `outputs/tables/{TABLE_CONTRASTS_TEX.name}`",
        "",
        "## Main Figure",
        "",
        "The main figure shows threshold-75 cohort-specific ATT estimates for female depression prevalence in ages 20-39. It uses one panel per five-year age group, a common y-axis, 95 percent confidence intervals, and a light shaded background for 2010-and-later treatment cohorts.",
        "",
        "The figure is deliberately narrow: it displays the clearest reusable cohort-landscape pattern without implying that the same pattern holds for anxiety, all ages, or every sex group.",
        "",
        "## Reading",
        "",
        "- Early cohorts are generally negative, meaning lower modeled depression prevalence after treatment relative to the comparison structure.",
        "- The G2012 cohort is positive in all four female age cells and statistically significant at 5 percent in ages 25-39.",
        "- Later cohorts are not uniformly positive, so the defensible interpretation is attenuation or reversal of earlier apparent benefits, not universal harm.",
        "- The post-2010 minus pre-2010 contrast table is the companion table for this figure.",
        "",
        "## Useful Caption Draft",
        "",
        "Cohort-specific ATT estimates for female depression prevalence at the mobile-75 threshold. The outcome is IHME/GBD modeled depressive-disorder prevalence in percentage points. Points report cohort-specific ATT estimates from DID_021; vertical lines are 95 percent confidence intervals. The shaded region marks cohorts first treated in 2010 or later. The figure shows that earlier mobile-diffusion cohorts tend to have negative estimates, while the post-2010 cohorts lose this apparent improvement and the G2012 cohort turns positive in the main age cells.",
        "",
        "## Current Checks",
        "",
        f"- G2012 significant at 5 percent for: {', '.join(sig_g2012) if sig_g2012 else 'none'}.",
        f"- Female depression post-2010 minus pre-2010 contrasts all p<0.01: {dep_female_all_sig}.",
        "",
        "## Manuscript Use",
        "",
        "Use this as a main results figure only with surrounding text that emphasizes cohort heterogeneity. The figure should be paired with a sentence noting that anxiety does not reproduce the same clean female-depression pattern and that GBD outcomes are modeled disorder-burden estimates.",
    ]
    REPORT_MD.write_text("\n".join(lines), encoding="utf-8")


def main() -> None:
    ensure_dirs()
    clean, contrasts = load_inputs()
    female_data = female_depression_m75(clean)
    female_data.to_csv(DATA_FEMALE_DEP, index=False, quoting=csv.QUOTE_MINIMAL)
    draw_female_depression_svg(female_data)
    female_table = make_female_depression_table(female_data)
    write_female_depression_tex(female_table)
    contrast_table = make_contrast_table(contrasts)
    write_contrast_tex(contrast_table)
    write_report(female_data, contrast_table)

    summary = {
        "script": "code/python/12_paper_did021_figures_tables.py",
        "created": date.today().isoformat(),
        "inputs": {
            "did_clean": str(DID_CLEAN),
            "did_contrasts": str(DID_CONTRASTS),
        },
        "outputs": {
            "figure": str(FIG_FEMALE_DEP),
            "figure_data": str(DATA_FEMALE_DEP),
            "female_depression_table_csv": str(TABLE_FEMALE_DEP_CSV),
            "female_depression_table_tex": str(TABLE_FEMALE_DEP_TEX),
            "contrast_table_csv": str(TABLE_CONTRASTS_CSV),
            "contrast_table_tex": str(TABLE_CONTRASTS_TEX),
            "report": str(REPORT_MD),
        },
        "rows": {
            "female_depression_plot_rows": int(len(female_data)),
            "contrast_table_rows": int(len(contrast_table)),
        },
    }
    SUMMARY_JSON.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
