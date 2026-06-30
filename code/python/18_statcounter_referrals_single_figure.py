"""Create a standalone StatCounter social-media referral figure.

Run from the project root with the bundled Python runtime, for example:

    python code/python/18_statcounter_referrals_single_figure.py

The figure recreates Panel B from the combined descriptive-context figure as a
single exhibit. It uses StatCounter country-year social-media referral shares;
these are platform shares among observed referrals/page views, not user counts
or total social-media traffic volume.
"""

from __future__ import annotations

import csv
import html
import json
import os
from datetime import date
from pathlib import Path
from typing import Callable

import pandas as pd
from PIL import Image, ImageDraw, ImageFont


PROJECT = Path(__file__).resolve().parents[2]
FIGURES = PROJECT / "outputs" / "figures"
FIGURE_DATA = FIGURES / "figure_data"
DOCS = PROJECT / "docs"
LOGS = PROJECT / "outputs" / "logs"

SOURCE_DATA = FIGURE_DATA / "paper_fig01_descriptive_context_mobile_facebook_data.csv"
OUT_SVG = FIGURES / "paper_statcounter_facebook_referrals_single.svg"
OUT_PNG = FIGURES / "paper_statcounter_facebook_referrals_single.png"
OUT_DATA = FIGURE_DATA / "paper_statcounter_facebook_referrals_single_data.csv"
REPORT_MD = DOCS / "paper_statcounter_facebook_referrals_single.md"
SUMMARY_JSON = LOGS / "18_statcounter_referrals_single_figure_summary.json"

YEAR_MIN = 2009
YEAR_MAX = 2019


def ensure_dirs() -> None:
    for path in [FIGURES, FIGURE_DATA, DOCS, LOGS]:
        path.mkdir(parents=True, exist_ok=True)


def load_data() -> pd.DataFrame:
    df = pd.read_csv(SOURCE_DATA)
    keep = [
        "year",
        "facebook_mean",
        "facebook_median",
        "fb_ge50_share",
        "fb_ge75_share",
        "fb_ge90_share",
    ]
    out = df[keep].copy()
    for col in keep:
        out[col] = pd.to_numeric(out[col], errors="coerce")
    out = out[(out["year"] >= YEAR_MIN) & (out["year"] <= YEAR_MAX)].copy()
    out = out[out["facebook_mean"].notna()].sort_values("year")
    out.to_csv(OUT_DATA, index=False, quoting=csv.QUOTE_MINIMAL)
    return out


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
        f'<text x="{x:.1f}" y="{y:.1f}" text-anchor="{anchor}"{transform}'
        f' font-family="Arial, sans-serif" font-size="{size}"'
        f' font-weight="{weight}" fill="{fill}">{html.escape(str(text))}</text>'
    )


def svg_line(
    x1: float,
    y1: float,
    x2: float,
    y2: float,
    *,
    stroke: str,
    width: float = 1.0,
    dash: str | None = None,
    opacity: float = 1.0,
) -> str:
    dash_attr = f' stroke-dasharray="{dash}"' if dash else ""
    return (
        f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}"'
        f' stroke="{stroke}" stroke-width="{width:.2f}" opacity="{opacity:.2f}"'
        f'{dash_attr}/>'
    )


def polyline_points(
    df: pd.DataFrame,
    y_col: str,
    x_map: Callable[[float], float],
    y_map: Callable[[float], float],
) -> str:
    rows = df[["year", y_col]].dropna().sort_values("year")
    return " ".join(
        f"{x_map(float(row.year)):.1f},{y_map(float(getattr(row, y_col))):.1f}"
        for row in rows.itertuples()
    )


def draw_svg(data: pd.DataFrame) -> None:
    width = 920
    height = 560
    margin_left = 92
    margin_right = 54
    margin_top = 92
    margin_bottom = 86
    plot_w = width - margin_left - margin_right
    plot_h = height - margin_top - margin_bottom
    grid = "#E3E3E3"
    axis = "#555555"
    fb_line = "#B65A3C"
    fb_share = "#796E9A"
    fb_share_light = "#C6BDD7"

    def x_map(year: float) -> float:
        return margin_left + (year - YEAR_MIN) / (YEAR_MAX - YEAR_MIN) * plot_w

    def y_map(value: float) -> float:
        return margin_top + plot_h - (value / 100) * plot_h

    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
        '<rect width="100%" height="100%" fill="#FFFFFF"/>',
        svg_text(width / 2, 34, "StatCounter social-media referrals", size=24, weight="700", anchor="middle"),
        svg_text(width / 2, 60, "Facebook share and Facebook-centered country shares, 2009-2019", size=14, fill="#555555", anchor="middle"),
        f'<rect x="{margin_left}" y="{margin_top}" width="{plot_w}" height="{plot_h}" fill="#FFFFFF" stroke="#BBBBBB" stroke-width="0.8"/>',
        f'<rect x="{x_map(2010):.1f}" y="{margin_top}" width="{x_map(2019) - x_map(2010):.1f}" height="{plot_h}" fill="#F5F0EB" opacity="0.72"/>',
    ]

    for tick in [0, 25, 50, 75, 100]:
        y = y_map(tick)
        parts.append(svg_line(margin_left, y, margin_left + plot_w, y, stroke=grid, width=0.8))
        parts.append(svg_text(margin_left - 10, y + 4, str(tick), size=11, fill=axis, anchor="end"))

    for tick in [2009, 2010, 2012, 2015, 2019]:
        x = x_map(tick)
        parts.append(svg_line(x, margin_top + plot_h, x, margin_top + plot_h + 5, stroke=axis, width=0.8))
        parts.append(svg_text(x, margin_top + plot_h + 23, str(tick), size=11, fill=axis, anchor="middle"))

    parts.append(svg_line(margin_left, y_map(50), margin_left + plot_w, y_map(50), stroke="#999999", width=1.1, dash="4 4"))
    parts.append(svg_line(margin_left, y_map(75), margin_left + plot_w, y_map(75), stroke="#999999", width=1.1, dash="4 4"))
    parts.append(
        f'<polyline points="{polyline_points(data, "facebook_mean", x_map, y_map)}"'
        f' fill="none" stroke="{fb_line}" stroke-width="3.2" stroke-linejoin="round" stroke-linecap="round"/>'
    )
    parts.append(
        f'<polyline points="{polyline_points(data, "fb_ge75_share", x_map, y_map)}"'
        f' fill="none" stroke="{fb_share}" stroke-width="2.8" stroke-linejoin="round" stroke-linecap="round"/>'
    )
    parts.append(
        f'<polyline points="{polyline_points(data, "fb_ge50_share", x_map, y_map)}"'
        f' fill="none" stroke="{fb_share_light}" stroke-width="2.4" stroke-linejoin="round"'
        f' stroke-linecap="round" stroke-dasharray="5 4"/>'
    )
    parts.append(svg_line(margin_left, margin_top + plot_h, margin_left + plot_w, margin_top + plot_h, stroke=axis, width=1.0))
    parts.append(svg_line(margin_left, margin_top, margin_left, margin_top + plot_h, stroke=axis, width=1.0))
    parts.append(svg_text(30, margin_top + plot_h / 2, "Percent", size=13, fill="#333333", anchor="middle", rotate=-90))
    parts.append(svg_text(margin_left + plot_w / 2, height - 27, "Year", size=13, fill="#333333", anchor="middle"))

    legend_y = margin_top + 18
    parts.append(svg_line(margin_left + 24, legend_y, margin_left + 58, legend_y, stroke=fb_line, width=3.2))
    parts.append(svg_text(margin_left + 68, legend_y + 5, "Mean Facebook share", size=12, fill="#444444"))
    parts.append(svg_line(margin_left + 238, legend_y, margin_left + 272, legend_y, stroke=fb_share, width=2.8))
    parts.append(svg_text(margin_left + 282, legend_y + 5, "Countries >=75% Facebook", size=12, fill="#444444"))
    parts.append(svg_line(margin_left + 516, legend_y, margin_left + 550, legend_y, stroke=fb_share_light, width=2.4, dash="5 4"))
    parts.append(svg_text(margin_left + 560, legend_y + 5, "Countries >=50% Facebook", size=12, fill="#444444"))

    parts.append(
        svg_text(
            width - 36,
            height - 8,
            "Source: StatCounter social-media referral shares. Descriptive platform-composition evidence only.",
            size=11,
            fill="#666666",
            anchor="end",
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
) -> None:
    tmp = Image.new("RGBA", (220, 70), (255, 255, 255, 0))
    draw = ImageDraw.Draw(tmp)
    bbox = draw.textbbox((0, 0), text, font=font)
    w = bbox[2] - bbox[0] + 10
    h = bbox[3] - bbox[1] + 10
    tmp = Image.new("RGBA", (w, h), (255, 255, 255, 0))
    draw = ImageDraw.Draw(tmp)
    draw.text((5, 5), text, font=font, fill=fill)
    rotated = tmp.rotate(angle, expand=True, resample=Image.Resampling.BICUBIC)
    x, y = xy
    image.alpha_composite(rotated, (int(round(x - rotated.width / 2)), int(round(y - rotated.height / 2))))


def draw_png(data: pd.DataFrame) -> None:
    width = 1380
    height = 840
    margin_left = 138
    margin_right = 82
    margin_top = 138
    margin_bottom = 130
    plot_w = width - margin_left - margin_right
    plot_h = height - margin_top - margin_bottom

    image = Image.new("RGBA", (width, height), "#FFFFFF")
    draw = ImageDraw.Draw(image)
    title_font = load_font(36, bold=True)
    subtitle_font = load_font(21)
    axis_font = load_font(20)
    tick_font = load_font(17)
    legend_font = load_font(18)
    note_font = load_font(15)

    grid = "#E3E3E3"
    axis = "#555555"
    fb_line = "#B65A3C"
    fb_share = "#796E9A"
    fb_share_light = "#C6BDD7"

    def x_map(year: float) -> float:
        return margin_left + (year - YEAR_MIN) / (YEAR_MAX - YEAR_MIN) * plot_w

    def y_map(value: float) -> float:
        return margin_top + plot_h - (value / 100) * plot_h

    draw.text((width / 2, 52), "StatCounter social-media referrals", font=title_font, fill="#222222", anchor="mm")
    draw.text((width / 2, 90), "Facebook share and Facebook-centered country shares, 2009-2019", font=subtitle_font, fill="#555555", anchor="mm")
    draw.rectangle((margin_left, margin_top, margin_left + plot_w, margin_top + plot_h), fill="#FFFFFF", outline="#BBBBBB", width=1)
    draw.rectangle((x_map(2010), margin_top, x_map(2019), margin_top + plot_h), fill="#F5F0EB")

    for tick in [0, 25, 50, 75, 100]:
        y = y_map(tick)
        draw.line((margin_left, y, margin_left + plot_w, y), fill=grid, width=2)
        draw.text((margin_left - 16, y), str(tick), font=tick_font, fill=axis, anchor="rm")

    for tick in [2009, 2010, 2012, 2015, 2019]:
        x = x_map(tick)
        draw.line((x, margin_top + plot_h, x, margin_top + plot_h + 7), fill=axis, width=2)
        draw.text((x, margin_top + plot_h + 33), str(tick), font=tick_font, fill=axis, anchor="mm")

    draw.line((margin_left, y_map(50), margin_left + plot_w, y_map(50)), fill="#999999", width=2)
    draw.line((margin_left, y_map(75), margin_left + plot_w, y_map(75)), fill="#999999", width=2)

    def points(y_col: str) -> list[tuple[float, float]]:
        rows = data[["year", y_col]].dropna().sort_values("year")
        return [(x_map(float(row.year)), y_map(float(getattr(row, y_col)))) for row in rows.itertuples()]

    draw.line(points("facebook_mean"), fill=fb_line, width=5, joint="curve")
    draw.line(points("fb_ge75_share"), fill=fb_share, width=4, joint="curve")
    draw.line(points("fb_ge50_share"), fill=fb_share_light, width=4, joint="curve")
    draw.line((margin_left, margin_top + plot_h, margin_left + plot_w, margin_top + plot_h), fill=axis, width=2)
    draw.line((margin_left, margin_top, margin_left, margin_top + plot_h), fill=axis, width=2)

    draw_rotated_text(image, (46, margin_top + plot_h / 2), "Percent", axis_font, "#333333", 90)
    draw.text((margin_left + plot_w / 2, height - 48), "Year", font=axis_font, fill="#333333", anchor="mm")

    legend_y = margin_top + 32
    draw.line((margin_left + 34, legend_y, margin_left + 82, legend_y), fill=fb_line, width=5)
    draw.text((margin_left + 96, legend_y), "Mean Facebook share", font=legend_font, fill="#444444", anchor="lm")
    draw.line((margin_left + 360, legend_y, margin_left + 408, legend_y), fill=fb_share, width=4)
    draw.text((margin_left + 422, legend_y), "Countries >=75% Facebook", font=legend_font, fill="#444444", anchor="lm")
    draw.line((margin_left + 748, legend_y, margin_left + 796, legend_y), fill=fb_share_light, width=4)
    draw.text((margin_left + 810, legend_y), "Countries >=50% Facebook", font=legend_font, fill="#444444", anchor="lm")

    note = "Source: StatCounter social-media referral shares. Descriptive platform-composition evidence only."
    draw.text((width - 38, height - 18), note, font=note_font, fill="#666666", anchor="rs")
    image.convert("RGB").save(OUT_PNG, quality=95)


def write_report(data: pd.DataFrame) -> None:
    fb_2011 = data.loc[data["year"] == 2011, "facebook_mean"].iloc[0]
    ge75_2011 = data.loc[data["year"] == 2011, "fb_ge75_share"].iloc[0]
    report = f"""# Standalone StatCounter Referral Figure

Date: {date.today().isoformat()}

This figure recreates Panel B of the combined descriptive-context figure as a
single exhibit.

## Contents

- Mean country-level Facebook share of StatCounter social-media referrals.
- Share of countries in which Facebook accounts for at least 75 percent of
  observed social-media referrals.
- Share of countries in which Facebook accounts for at least 50 percent of
  observed social-media referrals.

In 2011, the mean Facebook share is {fb_2011:.1f} percent and the share of
countries with Facebook at or above 75 percent is {ge75_2011:.1f} percent.

## Outputs

- SVG: `{OUT_SVG.relative_to(PROJECT)}`
- PNG: `{OUT_PNG.relative_to(PROJECT)}`
- Plotted data: `{OUT_DATA.relative_to(PROJECT)}`
"""
    REPORT_MD.write_text(report, encoding="utf-8")


def write_summary(data: pd.DataFrame) -> None:
    summary = {
        "script": str(Path(__file__).relative_to(PROJECT)),
        "created": date.today().isoformat(),
        "input": str(SOURCE_DATA),
        "outputs": {
            "svg": str(OUT_SVG),
            "png": str(OUT_PNG),
            "data": str(OUT_DATA),
            "report": str(REPORT_MD),
        },
        "year_range": [int(data["year"].min()), int(data["year"].max())],
        "rows": int(len(data)),
        "measurement_note": "StatCounter measures platform shares among social-media referrals/page views, not users or total social-media volume.",
    }
    SUMMARY_JSON.write_text(json.dumps(summary, indent=2), encoding="utf-8")


def main() -> None:
    ensure_dirs()
    data = load_data()
    draw_svg(data)
    draw_png(data)
    write_report(data)
    write_summary(data)
    print(json.dumps({"svg": str(OUT_SVG), "png": str(OUT_PNG), "data": str(OUT_DATA)}, indent=2))


if __name__ == "__main__":
    main()
