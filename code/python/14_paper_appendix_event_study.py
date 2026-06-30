"""Create appendix-ready G2012 event-study figure from DID_016 output.

Run from the project root with the bundled Python runtime, for example:

    python code/python/14_paper_appendix_event_study.py

This script reads already-estimated DID_016 event-study CSV output. It does
not run regressions.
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

EVENT_INPUT = TABLES / "did_016_g2012_fullpre_jointdrop_event_female_depression.csv"
SUMMARY_INPUT = TABLES / "did_016_g2012_fullpre_jointdrop_event_female_depression_summary.csv"

OUT_FIG = FIGURES / "appendix_did016_g2012_female_depression_event_study.svg"
OUT_DATA = FIGURE_DATA / "appendix_did016_g2012_female_depression_event_study_data.csv"
REPORT_MD = DOCS / "appendix_did016_event_study_figure.md"
SUMMARY_JSON = LOGS / "14_paper_appendix_event_study_summary.json"

AGE_ORDER = ["25_29", "30_34", "35_39"]
AGE_LABELS = {
    "25_29": "Ages 25-29",
    "30_34": "Ages 30-34",
    "35_39": "Ages 35-39",
}
SAMPLE_ORDER = ["full_sample", "drop_IRN_SDN_ZWE"]
SAMPLE_LABELS = {
    "full_sample": "A. Full sample",
    "drop_IRN_SDN_ZWE": "B. Drop Iran, Sudan, Zimbabwe",
}
AGE_COLORS = {
    "25_29": "#B65A3C",
    "30_34": "#2B6E70",
    "35_39": "#50586A",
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


def tick_label(value: float) -> str:
    if abs(value) < 1e-9:
        return "0"
    return f"{value:.1f}"


def load_event_data() -> tuple[pd.DataFrame, pd.DataFrame]:
    event = pd.read_csv(EVENT_INPUT)
    summary = pd.read_csv(SUMMARY_INPUT)
    numeric_cols = {
        "age_start",
        "age_end",
        "threshold",
        "target_cohort",
        "calendar_period",
        "event_time",
        "beta",
        "se",
        "ci95_low",
        "ci95_high",
        "p",
        "analysis_obs",
        "analysis_countries",
        "treated_countries",
        "target_countries",
        "effective_target_countries",
        "group_beta",
        "group_se",
        "group_p",
    }
    for df in [event, summary]:
        for col in numeric_cols.intersection(df.columns):
            df[col] = pd.to_numeric(df[col], errors="coerce")
    event = event[
        (event["outcome"] == "depression")
        & (event["sex"] == "female")
        & (event["age_group"].isin(AGE_ORDER))
        & (event["sample_variant"].isin(SAMPLE_ORDER))
    ].copy()
    if event.empty:
        raise ValueError("No DID_016 female depression event-study rows found.")
    event["sample_variant"] = pd.Categorical(event["sample_variant"], categories=SAMPLE_ORDER, ordered=True)
    event["age_group"] = pd.Categorical(event["age_group"], categories=AGE_ORDER, ordered=True)
    event = event.sort_values(["sample_variant", "age_group", "event_time"])
    event.to_csv(OUT_DATA, index=False, quoting=csv.QUOTE_MINIMAL)
    return event, summary


def draw_event_figure(event: pd.DataFrame) -> None:
    width = 1160
    height = 650
    left_positions = {"full_sample": 92, "drop_IRN_SDN_ZWE": 635}
    top = 130
    panel_w = 430
    panel_h = 360
    x_min, x_max = -10.5, 6.5
    y_min = math.floor(float(event["ci95_low"].min()) * 10) / 10 - 0.03
    y_max = math.ceil(float(event["ci95_high"].max()) * 10) / 10 + 0.03
    y_min = min(y_min, -0.10)
    y_max = max(y_max, 0.42)
    grid = "#E3E3E3"
    axis = "#555555"

    def x_map(value: float, left: float) -> float:
        return left + (value - x_min) / (x_max - x_min) * panel_w

    def y_map(value: float) -> float:
        return top + panel_h - (value - y_min) / (y_max - y_min) * panel_h

    def path_points(rows: pd.DataFrame, left: float) -> str:
        return " ".join(
            f"{x_map(float(r['event_time']), left):.1f},{y_map(float(r['beta'])):.1f}"
            for _, r in rows.sort_values("event_time").iterrows()
        )

    y_ticks = [-0.10, 0.00, 0.10, 0.20, 0.30, 0.40]
    x_ticks = [-10, -8, -6, -4, -2, 0, 2, 4, 6]
    parts: list[str] = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
        '<rect width="100%" height="100%" fill="#FFFFFF"/>',
        svg_text(54, 42, "Appendix event-study: G2012 female depression", size=23, weight="700"),
        svg_text(54, 70, "DID_016, mobile-75 threshold; full pre-period biennial event time; vertical lines are 95% confidence intervals", size=13, fill="#555555"),
    ]
    legend_x = 56
    for age in AGE_ORDER:
        parts.append(svg_line(legend_x, 98, legend_x + 28, 98, stroke=AGE_COLORS[age], width=3.0))
        parts.append(svg_circle(legend_x + 14, 98, 4.5, fill=AGE_COLORS[age]))
        parts.append(svg_text(legend_x + 36, 102, AGE_LABELS[age], size=12, fill="#333333"))
        legend_x += 155

    for sample in SAMPLE_ORDER:
        left = left_positions[sample]
        panel = event[event["sample_variant"].astype(str) == sample]
        parts.append(svg_rect(left, top, panel_w, panel_h, fill="#FFFFFF", stroke="#BBBBBB", width=0.8))
        parts.append(svg_rect(x_map(0, left), top, left + panel_w - x_map(0, left), panel_h, fill="#F5F0EB", opacity=0.72))
        for tick in y_ticks:
            y = y_map(tick)
            parts.append(svg_line(left, y, left + panel_w, y, stroke=grid, width=0.8))
            parts.append(svg_text(left - 8, y + 4, tick_label(tick), size=10, fill="#555555", anchor="end"))
        parts.append(svg_line(left, y_map(0), left + panel_w, y_map(0), stroke="#333333", width=1.1))
        parts.append(svg_line(x_map(0, left), top, x_map(0, left), top + panel_h, stroke="#777777", width=1.2, dash="5 4"))
        for tick in x_ticks:
            x = x_map(tick, left)
            parts.append(svg_line(x, top + panel_h, x, top + panel_h + 4, stroke=axis, width=0.8))
            parts.append(svg_text(x, top + panel_h + 20, str(tick), size=10, fill="#555555", anchor="middle"))
        parts.append(svg_line(left, top + panel_h, left + panel_w, top + panel_h, stroke=axis, width=1.0))
        parts.append(svg_line(left, top, left, top + panel_h, stroke=axis, width=1.0))
        parts.append(svg_text(left + 8, top - 13, SAMPLE_LABELS[sample], size=15, weight="700"))
        for age in AGE_ORDER:
            rows = panel[panel["age_group"].astype(str) == age].copy()
            color = AGE_COLORS[age]
            parts.append(
                f'<polyline points="{path_points(rows, left)}" fill="none" stroke="{color}" '
                'stroke-width="2.6" stroke-linejoin="round" stroke-linecap="round"/>'
            )
            for _, row in rows.iterrows():
                x = x_map(float(row["event_time"]), left)
                y = y_map(float(row["beta"]))
                lo = y_map(float(row["ci95_low"]))
                hi = y_map(float(row["ci95_high"]))
                p = float(row["p"])
                r = 4.7 if p < 0.05 else 4.0
                stroke = "#222222" if p < 0.05 else "#FFFFFF"
                parts.append(svg_line(x, lo, x, hi, stroke=color, width=1.8, opacity=0.58))
                parts.append(svg_line(x - 4, lo, x + 4, lo, stroke=color, width=1.8, opacity=0.58))
                parts.append(svg_line(x - 4, hi, x + 4, hi, stroke=color, width=1.8, opacity=0.58))
                parts.append(svg_circle(x, y, r, fill=color, stroke=stroke, width=1.0))

    parts.append(svg_text(25, top + panel_h / 2, "ATT(g,t), percentage points", size=12, fill="#333333", anchor="middle", rotate=-90))
    parts.append(svg_text(width / 2, height - 70, "Event time relative to G2012 threshold crossing", size=12, fill="#333333", anchor="middle"))
    parts.append(svg_text(width - 54, height - 28, "Source: DID_016 Stata output. Shaded region marks event time 0 and later.", size=11, fill="#666666", anchor="end"))
    parts.append("</svg>")
    OUT_FIG.write_text("\n".join(parts), encoding="utf-8")


def write_report(event: pd.DataFrame, summary: pd.DataFrame) -> None:
    full = summary[summary["sample_variant"] == "full_sample"]
    drop = summary[summary["sample_variant"] == "drop_IRN_SDN_ZWE"]
    lines = [
        "# Appendix DID_016 Event-Study Figure",
        "",
        f"Created: {date.today().isoformat()}",
        "",
        "## Outputs",
        "",
        f"- Figure: `outputs/figures/{OUT_FIG.name}`",
        f"- Figure data: `outputs/figures/figure_data/{OUT_DATA.name}`",
        "",
        "## Design",
        "",
        "The figure uses the DID_016 event-study output for the threshold-75 G2012 female-depression cells. It shows the full available pre-period in the biennial 2000-2019 panel, separately for the full sample and for the sample excluding Iran, Sudan, and Zimbabwe.",
        "",
        "The event-study figure is best used as an appendix transparency exhibit. It shows that the positive post-treatment path is not eliminated by dropping Iran, Sudan, and Zimbabwe, but it also makes the rising pre-treatment trajectory visible.",
        "",
        "## Support",
        "",
        f"- Full sample effective G2012 support: {int(full['effective_target_countries'].max()) if not full.empty else 'NA'} countries.",
        f"- Drop Iran/Sudan/Zimbabwe effective G2012 support: {int(drop['effective_target_countries'].max()) if not drop.empty else 'NA'} countries.",
        "",
        "## Caption Draft",
        "",
        "G2012 female-depression event studies. The figure plots DID_016 ATT(g,t) estimates for female depression prevalence at the mobile-75 threshold, by age group, with event time measured relative to the G2012 threshold-crossing cohort. Panel A uses the full sample; Panel B excludes Iran, Sudan, and Zimbabwe. Vertical lines report 95 percent confidence intervals. The post-treatment path remains positive in both samples, but the full pre-period shows a rising pre-treatment trajectory, so the figure is interpreted as transparency evidence for the cohort-specific pattern rather than as a clean event-study break at treatment.",
        "",
        "## Manuscript Use",
        "",
        "- Use in the appendix, not as a main text figure.",
        "- Refer to it when discussing pretrend concerns and influence checks around the focal G2012 female-depression result.",
        "- Pair it with text emphasizing that the preferred interpretation is cohort heterogeneity, not a clean discontinuity at the threshold year.",
    ]
    REPORT_MD.write_text("\n".join(lines), encoding="utf-8")


def main() -> None:
    ensure_dirs()
    event, summary = load_event_data()
    draw_event_figure(event)
    write_report(event, summary)
    out = {
        "script": "code/python/14_paper_appendix_event_study.py",
        "created": date.today().isoformat(),
        "inputs": {
            "event": str(EVENT_INPUT),
            "summary": str(SUMMARY_INPUT),
        },
        "outputs": {
            "figure": str(OUT_FIG),
            "data": str(OUT_DATA),
            "report": str(REPORT_MD),
        },
        "rows": {
            "event_rows": int(len(event)),
            "samples": sorted(event["sample_variant"].astype(str).unique().tolist()),
            "age_groups": sorted(event["age_group"].astype(str).unique().tolist()),
        },
    }
    SUMMARY_JSON.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2))


if __name__ == "__main__":
    main()
