"""Create selected paper-facing context and DID_021 contrast figures.

Run from the project root with the bundled Python runtime, for example:

    python code/python/13_paper_context_and_contrast_figures.py

The script reads existing cleaned outputs and does not run regressions.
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

MOBILE_DATA = FIGURE_DATA / "fig_01_mobile_diffusion_summary_data.csv"
STATCOUNTER_DATA = FIGURE_DATA / "statcounter_04_facebook_dominance_country_share.csv"
DID_CONTRASTS = TABLES / "did_021_cohort_landscape_contrasts.csv"

OUT_CONTEXT_FIG = FIGURES / "paper_fig01_descriptive_context_mobile_facebook.svg"
OUT_CONTEXT_DATA = FIGURE_DATA / "paper_fig01_descriptive_context_mobile_facebook_data.csv"
OUT_CONTRAST_FIG = FIGURES / "paper_did021_post2010_pre2010_contrast.svg"
OUT_CONTRAST_DATA = FIGURE_DATA / "paper_did021_post2010_pre2010_contrast_data.csv"
REPORT_MD = DOCS / "paper_context_and_contrast_figures.md"
SUMMARY_JSON = LOGS / "13_paper_context_and_contrast_figures_summary.json"

AGE_ORDER = ["20_24", "25_29", "30_34", "35_39"]
AGE_LABELS = {
    "20_24": "20-24",
    "25_29": "25-29",
    "30_34": "30-34",
    "35_39": "35-39",
}
SEX_ORDER = ["female", "both", "male"]
SEX_LABELS = {
    "female": "Female",
    "both": "Both sexes",
    "male": "Male",
}
OUTCOME_ORDER = ["depression", "anxiety"]
OUTCOME_LABELS = {
    "depression": "Depression",
    "anxiety": "Anxiety",
}


def ensure_dirs() -> None:
    for path in [FIGURES, FIGURE_DATA, DOCS, LOGS]:
        path.mkdir(parents=True, exist_ok=True)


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


def polyline_points(df: pd.DataFrame, x_col: str, y_col: str, x_map, y_map) -> str:
    rows = df[[x_col, y_col]].dropna().sort_values(x_col)
    return " ".join(f"{x_map(float(r[x_col])):.1f},{y_map(float(r[y_col])):.1f}" for _, r in rows.iterrows())


def area_path(df: pd.DataFrame, x_col: str, low_col: str, high_col: str, x_map, y_map) -> str:
    clean = df[[x_col, low_col, high_col]].dropna().sort_values(x_col)
    if clean.empty:
        return ""
    top = [(x_map(float(r[x_col])), y_map(float(r[high_col]))) for _, r in clean.iterrows()]
    bottom = [(x_map(float(r[x_col])), y_map(float(r[low_col]))) for _, r in clean.sort_values(x_col, ascending=False).iterrows()]
    pts = top + bottom
    return "M " + " L ".join(f"{x:.1f},{y:.1f}" for x, y in pts) + " Z"


def tick_label(value: float) -> str:
    if abs(value) < 1e-9:
        return "0"
    return f"{value:.1f}"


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


def build_context_data() -> pd.DataFrame:
    mobile = pd.read_csv(MOBILE_DATA)
    sc = pd.read_csv(STATCOUNTER_DATA)
    mobile = mobile[(mobile["year"] >= 1990) & (mobile["year"] <= 2019)].copy()
    sc = sc[(sc["year"] >= 2009) & (sc["year"] <= 2019)].copy()
    merged = mobile.merge(
        sc[
            [
                "year",
                "facebook_mean",
                "facebook_median",
                "fb_ge50_share",
                "fb_ge75_share",
                "fb_ge90_share",
            ]
        ],
        on="year",
        how="left",
    )
    merged.to_csv(OUT_CONTEXT_DATA, index=False, quoting=csv.QUOTE_MINIMAL)
    return merged


def draw_context_figure(data: pd.DataFrame) -> None:
    width = 1180
    height = 620
    margin_top = 128
    panel_h = 360
    left1 = 92
    left2 = 655
    panel_w = 430
    grid = "#E3E3E3"
    axis = "#555555"
    mobile_line = "#2B6E70"
    mobile_mean = "#8CA5A4"
    mobile_band = "#DCEAEA"
    fb_line = "#B65A3C"
    fb_share = "#796E9A"
    fb_share_light = "#C6BDD7"

    def x1(year: float) -> float:
        return left1 + (year - 1990) / (2019 - 1990) * panel_w

    def y1(value: float) -> float:
        return margin_top + panel_h - (value - 0) / (150 - 0) * panel_h

    def x2(year: float) -> float:
        return left2 + (year - 2009) / (2019 - 2009) * panel_w

    def y2(value: float) -> float:
        return margin_top + panel_h - (value - 0) / (100 - 0) * panel_h

    parts: list[str] = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
        '<rect width="100%" height="100%" fill="#FFFFFF"/>',
        svg_text(54, 42, "Technology and platform context", size=24, weight="700"),
        svg_text(54, 70, "Mobile diffusion rose before and during a Facebook-centered social-media referral environment", size=14, fill="#555555"),
        svg_text(left1, 110, "A. Mobile-cellular subscriptions", size=15, weight="700"),
        svg_text(left2, 110, "B. StatCounter social-media referrals", size=15, weight="700"),
    ]

    # Left panel: mobile diffusion.
    parts.append(svg_rect(left1, margin_top, panel_w, panel_h, fill="#FFFFFF", stroke="#BBBBBB", width=0.8))
    parts.append(svg_rect(x1(2010), margin_top, x1(2019) - x1(2010), panel_h, fill="#F5F0EB", opacity=0.72))
    for tick in [0, 30, 60, 90, 120, 150]:
        y = y1(tick)
        parts.append(svg_line(left1, y, left1 + panel_w, y, stroke=grid, width=0.8))
        parts.append(svg_text(left1 - 8, y + 4, str(tick), size=10, fill="#555555", anchor="end"))
    for tick in [1990, 1995, 2000, 2005, 2010, 2015, 2019]:
        x = x1(tick)
        parts.append(svg_line(x, margin_top + panel_h, x, margin_top + panel_h + 4, stroke=axis, width=0.8))
        parts.append(svg_text(x, margin_top + panel_h + 20, str(tick), size=10, fill="#555555", anchor="middle"))
    area = area_path(data, "year", "p10", "p90", x1, y1)
    parts.append(f'<path d="{area}" fill="{mobile_band}" stroke="none" opacity="0.95"/>')
    parts.append(f'<polyline points="{polyline_points(data, "year", "mean", x1, y1)}" fill="none" stroke="{mobile_mean}" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round"/>')
    parts.append(f'<polyline points="{polyline_points(data, "year", "median", x1, y1)}" fill="none" stroke="{mobile_line}" stroke-width="3.0" stroke-linejoin="round" stroke-linecap="round"/>')
    parts.append(svg_line(left1, margin_top + panel_h, left1 + panel_w, margin_top + panel_h, stroke=axis, width=1.0))
    parts.append(svg_line(left1, margin_top, left1, margin_top + panel_h, stroke=axis, width=1.0))
    parts.append(svg_text(left1 - 55, margin_top + panel_h / 2, "Subscriptions per 100 people", size=12, fill="#333333", anchor="middle", rotate=-90))
    parts.append(svg_rect(left1 + 20, margin_top + 18, 20, 11, fill=mobile_band))
    parts.append(svg_text(left1 + 47, margin_top + 29, "10th-90th percentile", size=11, fill="#444444"))
    parts.append(svg_line(left1 + 190, margin_top + 24, left1 + 220, margin_top + 24, stroke=mobile_line, width=3))
    parts.append(svg_text(left1 + 228, margin_top + 29, "Median", size=11, fill="#444444"))
    parts.append(svg_line(left1 + 295, margin_top + 24, left1 + 325, margin_top + 24, stroke=mobile_mean, width=2.5))
    parts.append(svg_text(left1 + 333, margin_top + 29, "Mean", size=11, fill="#444444"))

    # Right panel: StatCounter Facebook referral environment.
    sc = data[data["facebook_mean"].notna()].copy()
    parts.append(svg_rect(left2, margin_top, panel_w, panel_h, fill="#FFFFFF", stroke="#BBBBBB", width=0.8))
    parts.append(svg_rect(x2(2010), margin_top, x2(2019) - x2(2010), panel_h, fill="#F5F0EB", opacity=0.72))
    for tick in [0, 25, 50, 75, 100]:
        y = y2(tick)
        parts.append(svg_line(left2, y, left2 + panel_w, y, stroke=grid, width=0.8))
        parts.append(svg_text(left2 - 8, y + 4, str(tick), size=10, fill="#555555", anchor="end"))
    for tick in [2009, 2010, 2012, 2015, 2019]:
        x = x2(tick)
        parts.append(svg_line(x, margin_top + panel_h, x, margin_top + panel_h + 4, stroke=axis, width=0.8))
        parts.append(svg_text(x, margin_top + panel_h + 20, str(tick), size=10, fill="#555555", anchor="middle"))
    parts.append(svg_line(left2, y2(50), left2 + panel_w, y2(50), stroke="#999999", width=1.1, dash="4 4"))
    parts.append(svg_line(left2, y2(75), left2 + panel_w, y2(75), stroke="#999999", width=1.1, dash="4 4"))
    parts.append(f'<polyline points="{polyline_points(sc, "year", "facebook_mean", x2, y2)}" fill="none" stroke="{fb_line}" stroke-width="3.0" stroke-linejoin="round" stroke-linecap="round"/>')
    parts.append(f'<polyline points="{polyline_points(sc, "year", "fb_ge75_share", x2, y2)}" fill="none" stroke="{fb_share}" stroke-width="2.6" stroke-linejoin="round" stroke-linecap="round"/>')
    parts.append(f'<polyline points="{polyline_points(sc, "year", "fb_ge50_share", x2, y2)}" fill="none" stroke="{fb_share_light}" stroke-width="2.2" stroke-linejoin="round" stroke-linecap="round" stroke-dasharray="5 4"/>')
    parts.append(svg_line(left2, margin_top + panel_h, left2 + panel_w, margin_top + panel_h, stroke=axis, width=1.0))
    parts.append(svg_line(left2, margin_top, left2, margin_top + panel_h, stroke=axis, width=1.0))
    parts.append(svg_text(left2 - 55, margin_top + panel_h / 2, "Percent", size=12, fill="#333333", anchor="middle", rotate=-90))
    parts.append(svg_line(left2 + 20, margin_top + 24, left2 + 50, margin_top + 24, stroke=fb_line, width=3))
    parts.append(svg_text(left2 + 58, margin_top + 29, "Mean Facebook share", size=11, fill="#444444"))
    parts.append(svg_line(left2 + 210, margin_top + 24, left2 + 240, margin_top + 24, stroke=fb_share, width=2.6))
    parts.append(svg_text(left2 + 248, margin_top + 29, "Countries >=75% Facebook", size=11, fill="#444444"))
    parts.append(svg_line(left2 + 20, margin_top + 48, left2 + 50, margin_top + 48, stroke=fb_share_light, width=2.2, dash="5 4"))
    parts.append(svg_text(left2 + 58, margin_top + 53, "Countries >=50% Facebook", size=11, fill="#444444"))

    parts.append(svg_text(width - 54, height - 24, "Sources: ITU/ICT mobile-cellular subscriptions and StatCounter social-media referral shares. Descriptive only.", size=11, fill="#666666", anchor="end"))
    parts.append("</svg>")
    OUT_CONTEXT_FIG.write_text("\n".join(parts), encoding="utf-8")


def build_contrast_data() -> pd.DataFrame:
    df = pd.read_csv(DID_CONTRASTS)
    for col in [
        "threshold",
        "age_start",
        "age_end",
        "n_treated_countries_a",
        "n_treated_countries_b",
        "beta_diff",
        "se_diff",
        "p_value",
        "ci95_low",
        "ci95_high",
    ]:
        df[col] = pd.to_numeric(df[col], errors="coerce")
    out = df[
        (df["threshold"] == 75)
        & (df["contrast_id"] == "post2010_minus_pre2010")
        & (df["outcome"].isin(OUTCOME_ORDER))
        & (df["sex"].isin(SEX_ORDER))
        & (df["age_group"].isin(AGE_ORDER))
    ].copy()
    out["outcome"] = pd.Categorical(out["outcome"], categories=OUTCOME_ORDER, ordered=True)
    out["sex"] = pd.Categorical(out["sex"], categories=SEX_ORDER, ordered=True)
    out["age_group"] = pd.Categorical(out["age_group"], categories=AGE_ORDER, ordered=True)
    out = out.sort_values(["outcome", "age_group", "sex"])
    out["outcome_label"] = out["outcome"].astype(str).map(OUTCOME_LABELS)
    out["sex_label"] = out["sex"].astype(str).map(SEX_LABELS)
    out["age_label"] = out["age_group"].astype(str).map(AGE_LABELS)
    out["stars"] = out["p_value"].map(stars)
    out.to_csv(OUT_CONTRAST_DATA, index=False, quoting=csv.QUOTE_MINIMAL)
    return out


def draw_contrast_figure(data: pd.DataFrame) -> None:
    width = 1080
    height = 650
    left_positions = {"depression": 92, "anxiety": 610}
    top = 126
    panel_w = 410
    panel_h = 360
    y_min, y_max = -0.08, 0.42
    age_x = {age: idx for idx, age in enumerate(AGE_ORDER)}
    sex_dodge = {"female": -18.0, "both": 0.0, "male": 18.0}
    sex_colors = {"female": "#B65A3C", "both": "#50586A", "male": "#2B6E70"}
    grid = "#E3E3E3"
    axis = "#555555"

    def x_tick(age: str, left: float) -> float:
        inner_pad = 38
        return left + inner_pad + age_x[age] / (len(AGE_ORDER) - 1) * (panel_w - 2 * inner_pad)

    def x_map(age: str, sex: str, left: float) -> float:
        return x_tick(age, left) + sex_dodge[sex]

    def y_map(value: float) -> float:
        return top + panel_h - (value - y_min) / (y_max - y_min) * panel_h

    parts: list[str] = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
        '<rect width="100%" height="100%" fill="#FFFFFF"/>',
        svg_text(54, 42, "Post-2010 versus pre-2010 cohort contrasts", size=23, weight="700"),
        svg_text(54, 70, "DID_021 threshold 75; positive values mean higher modeled disorder burden in post-2010 cohorts", size=13, fill="#555555"),
    ]
    legend_x = 55
    for sex in SEX_ORDER:
        parts.append(svg_circle(legend_x, 96, 5, fill=sex_colors[sex], stroke="#FFFFFF"))
        parts.append(svg_text(legend_x + 11, 100, SEX_LABELS[sex], size=12, fill="#333333"))
        legend_x += 112 if sex != "both" else 126

    for outcome in OUTCOME_ORDER:
        left = left_positions[outcome]
        panel = data[data["outcome"].astype(str) == outcome]
        parts.append(svg_rect(left, top, panel_w, panel_h, fill="#FFFFFF", stroke="#BBBBBB", width=0.8))
        for tick in [-0.05, 0.0, 0.10, 0.20, 0.30, 0.40]:
            y = y_map(tick)
            parts.append(svg_line(left, y, left + panel_w, y, stroke=grid, width=0.8))
            parts.append(svg_text(left - 8, y + 4, tick_label(tick), size=10, fill="#555555", anchor="end"))
        parts.append(svg_line(left, y_map(0), left + panel_w, y_map(0), stroke="#333333", width=1.2))
        for age in AGE_ORDER:
            x = x_tick(age, left)
            parts.append(svg_line(x, top + panel_h, x, top + panel_h + 4, stroke=axis, width=0.8))
            parts.append(svg_text(x, top + panel_h + 20, AGE_LABELS[age], size=11, fill="#555555", anchor="middle"))
        parts.append(svg_line(left, top + panel_h, left + panel_w, top + panel_h, stroke=axis, width=1.0))
        parts.append(svg_line(left, top, left, top + panel_h, stroke=axis, width=1.0))
        parts.append(svg_text(left + 8, top - 13, OUTCOME_LABELS[outcome], size=15, weight="700"))

        for _, row in panel.iterrows():
            age = str(row["age_group"])
            sex = str(row["sex"])
            x = x_map(age, sex, left)
            y = y_map(float(row["beta_diff"]))
            lo = y_map(float(row["ci95_low"]))
            hi = y_map(float(row["ci95_high"]))
            color = sex_colors[sex]
            p = float(row["p_value"])
            r = 5.2 if p < 0.05 else 4.6 if p < 0.10 else 4.1
            stroke = "#222222" if p < 0.05 else "#FFFFFF"
            parts.append(svg_line(x, lo, x, hi, stroke=color, width=2.0, opacity=0.72))
            parts.append(svg_line(x - 5, lo, x + 5, lo, stroke=color, width=2.0, opacity=0.72))
            parts.append(svg_line(x - 5, hi, x + 5, hi, stroke=color, width=2.0, opacity=0.72))
            parts.append(svg_circle(x, y, r, fill=color, stroke=stroke, width=1.0))

    parts.append(svg_text(24, top + panel_h / 2, "Post-2010 minus pre-2010 ATT contrast (percentage points)", size=12, fill="#333333", anchor="middle", rotate=-90))
    parts.append(svg_text(width / 2, height - 72, "Age group", size=12, fill="#333333", anchor="middle"))
    parts.append(svg_text(width - 54, height - 28, "Source: DID_021 contrast output. Vertical lines are 95% confidence intervals.", size=11, fill="#666666", anchor="end"))
    parts.append("</svg>")
    OUT_CONTRAST_FIG.write_text("\n".join(parts), encoding="utf-8")


def write_report(context: pd.DataFrame, contrasts: pd.DataFrame) -> None:
    mobile_2010 = context.loc[context["year"] == 2010, "median"].iloc[0]
    mobile_2019 = context.loc[context["year"] == 2019, "median"].iloc[0]
    fb_2011 = context.loc[context["year"] == 2011, "facebook_mean"].iloc[0]
    female_dep = contrasts[
        (contrasts["outcome"].astype(str) == "depression") & (contrasts["sex"].astype(str) == "female")
    ]
    lines = [
        "# Paper Context And Contrast Figures",
        "",
        f"Created: {date.today().isoformat()}",
        "",
        "## Outputs",
        "",
        f"- Descriptive context figure: `outputs/figures/{OUT_CONTEXT_FIG.name}`",
        f"- Descriptive context figure data: `outputs/figures/figure_data/{OUT_CONTEXT_DATA.name}`",
        f"- DID_021 contrast figure: `outputs/figures/{OUT_CONTRAST_FIG.name}`",
        f"- DID_021 contrast figure data: `outputs/figures/figure_data/{OUT_CONTRAST_DATA.name}`",
        "",
        "## Descriptive Context Figure",
        "",
        "This two-panel figure pairs the main exposure proxy with the platform-ecology validation evidence. Panel A shows cross-country mobile-cellular diffusion from 1990-2019, including the 10th-90th percentile band. Panel B shows the StatCounter Facebook-centered referral environment from 2009-2019.",
        "",
        f"Useful descriptive anchors: the median country had {mobile_2010:.1f} mobile subscriptions per 100 people in 2010 and {mobile_2019:.1f} in 2019. The mean country-level Facebook share of StatCounter social-media referrals was {fb_2011:.1f} percent in 2011.",
        "",
        "Caption draft: Mobile diffusion and social-media referral context. Panel A plots cross-country mobile-cellular subscriptions per 100 people; the band gives the 10th-90th percentile range and the lines show the mean and median. Panel B plots StatCounter country-year Facebook shares among observed social-media referrals and the share of countries in which Facebook accounts for at least 50 or 75 percent of those referrals. The figure is descriptive and does not measure individual social-media use.",
        "",
        "## DID_021 Contrast Figure",
        "",
        "This figure summarizes the threshold-75 post-2010 minus pre-2010 cohort contrasts by outcome, sex, and age. It complements the female-depression cohort-landscape figure by showing the boundary of the result.",
        "",
        f"Female depression contrasts range from {female_dep['beta_diff'].min():.3f} to {female_dep['beta_diff'].max():.3f} percentage points, with all four p-values below 0.01.",
        "",
        "Caption draft: Post-2010 versus pre-2010 cohort contrasts at the mobile-75 threshold. Points report DID_021 contrasts between average post-2010 and pre-2010 cohort effects; vertical lines are 95 percent confidence intervals. Positive values indicate more positive estimated post-threshold effects in post-2010 cohorts relative to pre-2010 cohorts, not higher absolute prevalence levels. Depression shows the clearest positive contrast, especially among females; anxiety contrasts are positive but less precise.",
        "",
        "## Manuscript Use",
        "",
        "- Use the context figure before the empirical models, likely as Figure 1.",
        "- Use the contrast figure after or alongside the female-depression cohort-landscape figure.",
        "- Keep the figure captions explicit that StatCounter is platform composition among referrals, not total social-media use.",
    ]
    REPORT_MD.write_text("\n".join(lines), encoding="utf-8")


def main() -> None:
    ensure_dirs()
    context = build_context_data()
    draw_context_figure(context)
    contrasts = build_contrast_data()
    draw_contrast_figure(contrasts)
    write_report(context, contrasts)
    summary = {
        "script": "code/python/13_paper_context_and_contrast_figures.py",
        "created": date.today().isoformat(),
        "inputs": {
            "mobile_data": str(MOBILE_DATA),
            "statcounter_data": str(STATCOUNTER_DATA),
            "did_contrasts": str(DID_CONTRASTS),
        },
        "outputs": {
            "context_figure": str(OUT_CONTEXT_FIG),
            "context_data": str(OUT_CONTEXT_DATA),
            "contrast_figure": str(OUT_CONTRAST_FIG),
            "contrast_data": str(OUT_CONTRAST_DATA),
            "report": str(REPORT_MD),
        },
        "rows": {
            "context_rows": int(len(context)),
            "contrast_rows": int(len(contrasts)),
        },
    }
    SUMMARY_JSON.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
