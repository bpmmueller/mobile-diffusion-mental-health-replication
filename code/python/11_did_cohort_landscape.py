"""Build DID cohort landscape tables from existing outputs.

Run from the project root:

    python code/python/11_did_cohort_landscape.py

This script reads existing Stata output CSVs from DID_002, DID_006, and
DID_008. It does not run regressions. It consolidates cohort-level treatment
effects into long and compact landscape tables with sign, significance,
support, and precision classifications.
"""

from __future__ import annotations

import csv
import json
import math
from datetime import date
from pathlib import Path

import pandas as pd


PROJECT = Path(__file__).resolve().parents[2]
TABLES = PROJECT / "outputs" / "tables"
LOGS = PROJECT / "outputs" / "logs"
DOCS = PROJECT / "docs"

INPUTS = {
    "did002_group": TABLES / "did_002_mobile100_persist_group.csv",
    "did002_timing": TABLES / "did_002_mobile100_persist_country_timing.csv",
    "did006_group": TABLES / "did_006_cohort_era_heterogeneity_group.csv",
    "did006_era": TABLES / "did_006_cohort_era_heterogeneity_era.csv",
    "did008_group": TABLES / "did_008_threshold_targeted_group.csv",
}

OUT_LONG = TABLES / "did_cohort_landscape_long.csv"
OUT_SUMMARY = TABLES / "did_cohort_landscape_summary.csv"
OUT_FEMALE_DEP_M100 = TABLES / "did_cohort_landscape_female_depression_m100_biennial.csv"
OUT_FEMALE_DEP_THRESHOLDS = TABLES / "did_cohort_landscape_female_depression_thresholds.csv"
OUT_ALLAGES_M100 = TABLES / "did_cohort_landscape_allages_m100_2005_2019.csv"
OUT_ERA = TABLES / "did_cohort_landscape_era_summary.csv"
DOC_MD = DOCS / "did_cohort_landscape.md"
SUMMARY_JSON = LOGS / "11_did_cohort_landscape_summary.json"

SUBSTANTIVE_BAND_PP = 0.10


def ensure_dirs() -> None:
    for path in [TABLES, LOGS, DOCS]:
        path.mkdir(parents=True, exist_ok=True)


def write_csv(path: Path, df: pd.DataFrame) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    df.to_csv(path, index=False, quoting=csv.QUOTE_MINIMAL)


def to_num(series: pd.Series) -> pd.Series:
    return pd.to_numeric(series, errors="coerce")


def cohort_era(period: float | int | None) -> str:
    if period is None or pd.isna(period):
        return ""
    p = int(period)
    if p < 2006:
        return "pre_2006"
    if 2006 <= p <= 2009:
        return "transition_2006_2009"
    if 2010 <= p <= 2013:
        return "early_2010_2013"
    if 2014 <= p <= 2019:
        return "late_2014_2019"
    return "other"


def support_class(value: float | int | None) -> str:
    if value is None or pd.isna(value):
        return "support_not_reported"
    n = int(value)
    if n < 3:
        return "very_thin"
    if n < 8:
        return "thin"
    if n < 15:
        return "moderate"
    return "broad"


def effect_class(row: pd.Series) -> str:
    beta = row["beta"]
    p = row["p_value"]
    ci_low = row["ci95_low"]
    ci_high = row["ci95_high"]
    if pd.isna(beta) or pd.isna(p) or pd.isna(ci_low) or pd.isna(ci_high):
        return "missing"
    if p < 0.05 and ci_high < 0:
        return "negative_sig_5_improvement"
    if p < 0.05 and ci_low > 0:
        return "positive_sig_5_worsening"
    if p < 0.10 and beta < 0:
        return "negative_sig_10_improvement"
    if p < 0.10 and beta > 0:
        return "positive_sig_10_worsening"
    if ci_low > -SUBSTANTIVE_BAND_PP and ci_high < SUBSTANTIVE_BAND_PP:
        return "tight_null_within_0p10pp"
    if ci_low > -SUBSTANTIVE_BAND_PP:
        return "null_rules_out_0p10pp_improvement"
    if ci_high < SUBSTANTIVE_BAND_PP:
        return "null_rules_out_0p10pp_worsening"
    return "imprecise_null"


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


def fmt_num(value: float | None, digits: int = 3) -> str:
    if value is None or pd.isna(value):
        return ""
    return f"{float(value):.{digits}f}"


def fmt_cell(beta: float | None, p: float | None, support: float | None) -> str:
    if beta is None or pd.isna(beta):
        return ""
    s = stars(p)
    n = "" if support is None or pd.isna(support) else f" [{int(support)}]"
    return f"{fmt_num(beta)}{s}{n}"


def load_did002() -> pd.DataFrame:
    group = pd.read_csv(INPUTS["did002_group"])
    group = group[group["result_type"] == "group"].copy()
    for col in ["cohort_year", "beta", "se", "p_value", "ci95_low", "ci95_high"]:
        group[col] = to_num(group[col])

    timing = pd.read_csv(INPUTS["did002_timing"])
    timing["g_m100_persist"] = to_num(timing["g_m100_persist"])
    counts = (
        timing[timing["treatment_status"] == "treated_2006_2019"]
        .groupby("g_m100_persist")
        .size()
        .reset_index(name="n_cohort_countries")
        .rename(columns={"g_m100_persist": "cohort_period"})
    )

    out = pd.DataFrame(
        {
            "source": "DID_002",
            "design_label": "m100_persist_allages_both_2005_2019",
            "threshold": 100,
            "panel": "annual_2005_2019",
            "outcome": group["outcome"],
            "age_group": "all_ages",
            "age_start": pd.NA,
            "age_end": pd.NA,
            "sex": "both",
            "effect_label": group["effect_label"],
            "cohort_period": group["cohort_year"],
            "beta": group["beta"],
            "se": group["se"],
            "p_value": group["p_value"],
            "ci95_low": group["ci95_low"],
            "ci95_high": group["ci95_high"],
            "n_cohort_countries": pd.NA,
            "n_eff_first_att": pd.NA,
            "cell_role": "all_ages_both_sexes",
            "notes": "DID_002 all-ages/both-sexes threshold-100 annual design",
        }
    )
    out = out.merge(counts, on="cohort_period", how="left", suffixes=("", "_from_timing"))
    out["n_cohort_countries"] = out["n_cohort_countries_from_timing"]
    out = out.drop(columns=["n_cohort_countries_from_timing"])
    return out


def load_did006() -> pd.DataFrame:
    group = pd.read_csv(INPUTS["did006_group"])
    for col in [
        "age_start",
        "age_end",
        "cohort_period",
        "n_treated_countries_cohort",
        "beta",
        "se",
        "p_value",
        "ci95_low",
        "ci95_high",
    ]:
        group[col] = to_num(group[col])
    out = pd.DataFrame(
        {
            "source": "DID_006",
            "design_label": "m100_persist_biennial_2000_2019_cohort_era",
            "threshold": 100,
            "panel": "biennial_2000_2019",
            "outcome": group["outcome"],
            "age_group": group["age_group"],
            "age_start": group["age_start"],
            "age_end": group["age_end"],
            "sex": group["sex"],
            "effect_label": group["effect_label"],
            "cohort_period": group["cohort_period"],
            "beta": group["beta"],
            "se": group["se"],
            "p_value": group["p_value"],
            "ci95_low": group["ci95_low"],
            "ci95_high": group["ci95_high"],
            "n_cohort_countries": group["n_treated_countries_cohort"],
            "n_eff_first_att": pd.NA,
            "cell_role": group["cell_role"],
            "notes": "DID_006 targeted age-sex cohort effects at threshold 100",
        }
    )
    return out


def load_did008() -> pd.DataFrame:
    group = pd.read_csv(INPUTS["did008_group"])
    group = group[group["effect_label"].astype(str).str.startswith("G")].copy()
    group = group[group["effect_label"] != "GAverage"].copy()
    for col in [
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
    ]:
        group[col] = to_num(group[col])
    out = pd.DataFrame(
        {
            "source": "DID_008",
            "design_label": group["threshold"].map(lambda x: f"m{int(x)}_female_depression_biennial_2000_2019_targeted"),
            "threshold": group["threshold"],
            "panel": "biennial_2000_2019",
            "outcome": "depression",
            "age_group": group["age_group"],
            "age_start": group["age_start"],
            "age_end": group["age_end"],
            "sex": group["sex"],
            "effect_label": group["effect_label"],
            "cohort_period": group["cohort_period"],
            "beta": group["beta"],
            "se": group["se"],
            "p_value": group["p_value"],
            "ci95_low": group["ci95_low"],
            "ci95_high": group["ci95_high"],
            "n_cohort_countries": group["n_cohort_countries"],
            "n_eff_first_att": group["n_eff_first_att"],
            "cell_role": "target_female_20_39",
            "notes": "DID_008 targeted female-depression threshold scan",
        }
    )
    return out


def add_classifications(df: pd.DataFrame) -> pd.DataFrame:
    out = df.copy()
    out["cohort_period"] = to_num(out["cohort_period"])
    out["cohort_era"] = out["cohort_period"].map(cohort_era)
    out["direction"] = out["beta"].map(lambda x: "negative_improvement" if pd.notna(x) and x < 0 else ("positive_worsening" if pd.notna(x) and x > 0 else "zero_or_missing"))
    out["sig_level"] = out["p_value"].map(lambda x: "p<0.01" if pd.notna(x) and x < 0.01 else ("p<0.05" if pd.notna(x) and x < 0.05 else ("p<0.10" if pd.notna(x) and x < 0.10 else "ns")))
    out["effect_class"] = out.apply(effect_class, axis=1)
    out["support_count_for_class"] = out["n_eff_first_att"].combine_first(out["n_cohort_countries"])
    out["support_class"] = out["support_count_for_class"].map(support_class)
    out["rules_out_0p10pp_improvement"] = out["ci95_low"] > -SUBSTANTIVE_BAND_PP
    out["rules_out_0p10pp_worsening"] = out["ci95_high"] < SUBSTANTIVE_BAND_PP
    out["formatted_effect"] = [
        fmt_cell(beta, p, support)
        for beta, p, support in zip(out["beta"], out["p_value"], out["support_count_for_class"])
    ]
    order = [
        "source",
        "design_label",
        "threshold",
        "panel",
        "outcome",
        "age_group",
        "age_start",
        "age_end",
        "sex",
        "cell_role",
        "effect_label",
        "cohort_period",
        "cohort_era",
        "beta",
        "se",
        "p_value",
        "ci95_low",
        "ci95_high",
        "formatted_effect",
        "direction",
        "sig_level",
        "effect_class",
        "n_cohort_countries",
        "n_eff_first_att",
        "support_count_for_class",
        "support_class",
        "rules_out_0p10pp_improvement",
        "rules_out_0p10pp_worsening",
        "notes",
    ]
    return out[order].sort_values(
        ["source", "threshold", "outcome", "sex", "age_start", "cohort_period"],
        na_position="first",
    )


def build_summary(df: pd.DataFrame) -> pd.DataFrame:
    grouped = (
        df.groupby(["source", "design_label", "threshold", "outcome", "sex", "age_group", "cohort_era", "effect_class"], dropna=False)
        .size()
        .reset_index(name="n_effects")
    )
    totals = (
        df.groupby(["source", "design_label", "threshold", "outcome", "sex", "age_group", "cohort_era"], dropna=False)
        .size()
        .reset_index(name="n_effects_total")
    )
    out = grouped.merge(
        totals,
        on=["source", "design_label", "threshold", "outcome", "sex", "age_group", "cohort_era"],
        how="left",
    )
    out["share_effects"] = out["n_effects"] / out["n_effects_total"]
    return out.sort_values(["source", "threshold", "outcome", "sex", "age_group", "cohort_era", "effect_class"])


def pivot_landscape(df: pd.DataFrame, filter_mask: pd.Series, index_cols: list[str], columns: str) -> pd.DataFrame:
    tmp = df[filter_mask].copy()
    if tmp.empty:
        return tmp
    wide = tmp.pivot_table(
        index=index_cols,
        columns=columns,
        values="formatted_effect",
        aggfunc="first",
    ).reset_index()
    wide.columns.name = None
    return wide


def load_era_summary() -> pd.DataFrame:
    era = pd.read_csv(INPUTS["did006_era"])
    for col in ["age_start", "age_end", "n_treated_countries_era", "beta", "se", "p_value", "ci95_low", "ci95_high"]:
        era[col] = to_num(era[col])
    era["source"] = "DID_006"
    era["design_label"] = "m100_persist_biennial_2000_2019_cohort_era"
    era["direction"] = era["beta"].map(lambda x: "negative_improvement" if pd.notna(x) and x < 0 else ("positive_worsening" if pd.notna(x) and x > 0 else "zero_or_missing"))
    era["sig_level"] = era["p_value"].map(lambda x: "p<0.01" if pd.notna(x) and x < 0.01 else ("p<0.05" if pd.notna(x) and x < 0.05 else ("p<0.10" if pd.notna(x) and x < 0.10 else "ns")))
    era["formatted_effect"] = [
        fmt_cell(beta, p, support)
        for beta, p, support in zip(era["beta"], era["p_value"], era["n_treated_countries_era"])
    ]
    return era[
        [
            "source",
            "design_label",
            "outcome",
            "age_group",
            "age_start",
            "age_end",
            "sex",
            "cell_role",
            "era_id",
            "era_label",
            "cohort_periods",
            "n_cohorts",
            "n_treated_countries_era",
            "beta",
            "se",
            "p_value",
            "ci95_low",
            "ci95_high",
            "formatted_effect",
            "direction",
            "sig_level",
        ]
    ]


def get_value(df: pd.DataFrame, **kwargs) -> pd.Series:
    mask = pd.Series(True, index=df.index)
    for key, value in kwargs.items():
        mask &= df[key].eq(value)
    hit = df[mask]
    if hit.empty:
        return pd.Series(dtype=object)
    return hit.iloc[0]


def write_memo(df: pd.DataFrame, era: pd.DataFrame) -> None:
    fdep100 = df[
        (df["source"] == "DID_006")
        & (df["outcome"] == "depression")
        & (df["sex"] == "female")
        & (df["age_group"].isin(["20_24", "25_29", "30_34", "35_39"]))
    ].copy()

    rows = []
    for cohort in [2004, 2010, 2012, 2014, 2016, 2018]:
        subset = fdep100[fdep100["cohort_period"] == cohort]
        if subset.empty:
            continue
        rows.append(
            {
                "cohort": int(cohort),
                "mean_beta": subset["beta"].mean(),
                "n_negative_sig_10": int(subset["effect_class"].str.startswith("negative_sig").sum()),
                "n_positive_sig_10": int(subset["effect_class"].str.startswith("positive_sig").sum()),
                "n_cells": int(len(subset)),
                "support_min": int(subset["support_count_for_class"].min()),
                "support_max": int(subset["support_count_for_class"].max()),
            }
        )
    cohort_summary = pd.DataFrame(rows)

    fdep75 = df[
        (df["source"] == "DID_008")
        & (df["threshold"] == 75)
        & (df["sex"] == "female")
        & (df["outcome"] == "depression")
        & (df["age_group"].isin(["20_24", "25_29", "30_34", "35_39"]))
        & (df["cohort_period"] == 2012)
    ].copy()

    lines = []
    lines.append("# DID Cohort Landscape")
    lines.append("")
    lines.append(f"Date: {date.today().isoformat()}")
    lines.append("")
    lines.append("## Purpose")
    lines.append("")
    lines.append("This memo consolidates existing cohort-level staggered-DID outputs. It does not run new regressions.")
    lines.append("")
    lines.append("The goal is to see whether the evidence suggests a broad early-benefit-to-later-null-or-worse pattern, rather than focusing only on the Lesotho/Mali/Senegal/Iran/China G2012 result.")
    lines.append("")
    lines.append("## Inputs")
    lines.append("")
    for key, path in INPUTS.items():
        lines.append(f"- `{path.relative_to(PROJECT)}`")
    lines.append("")
    lines.append("## Outputs")
    lines.append("")
    for path in [OUT_LONG, OUT_SUMMARY, OUT_FEMALE_DEP_M100, OUT_FEMALE_DEP_THRESHOLDS, OUT_ALLAGES_M100, OUT_ERA]:
        lines.append(f"- `{path.relative_to(PROJECT)}`")
    lines.append("")
    lines.append("## Sign Convention")
    lines.append("")
    lines.append("The outcomes are GBD prevalence measures. Negative coefficients mean lower modeled prevalence, which is an improvement in mental-health burden. Positive coefficients mean higher modeled prevalence, which is deterioration.")
    lines.append("")
    lines.append("## Main Read")
    lines.append("")
    lines.append("For the threshold-100 biennial DID_006 female-depression cells, the strongest broad pattern is cohort-level, not aggregate:")
    lines.append("")
    for row in cohort_summary.itertuples():
        lines.append(
            f"- G{row.cohort}: mean beta across female ages 20-39 = {fmt_num(row.mean_beta, 3)}; "
            f"{row.n_negative_sig_10} negative-significant cells and {row.n_positive_sig_10} positive-significant cells "
            f"out of {row.n_cells}; support range {row.support_min}-{row.support_max} countries."
        )
    lines.append("")
    lines.append("The threshold-100 landscape therefore matches the earlier qualitative impression only partially: early G2004 and G2010 cohorts are negative for female depression, while G2016 and G2018 are positive, but the late positive cohorts have thin support.")
    lines.append("")
    if not fdep75.empty:
        lines.append("For the targeted threshold-75 DID_008 G2012 female-depression cells:")
        lines.append("")
        for row in fdep75.sort_values("age_start").itertuples():
            lines.append(
                f"- Ages {row.age_group}: beta = {fmt_num(row.beta, 3)}{stars(row.p_value)}, "
                f"95% CI [{fmt_num(row.ci95_low, 3)}, {fmt_num(row.ci95_high, 3)}], "
                f"effective support = {int(row.support_count_for_class)} countries."
            )
        lines.append("")
        lines.append("This is the targeted result already explored in detail. The landscape table places it beside the broader cohort record rather than making it carry the paper alone.")
        lines.append("")
    lines.append("The all-ages threshold-100 DID_002 landscape is mostly null for primary outcomes. It is useful because it shows that crossing the persistent 100-per-100 threshold does not generate a simple average all-country/all-age deterioration in depression or anxiety.")
    lines.append("")
    lines.append("## Interpretation")
    lines.append("")
    lines.append("The broadest defensible claim is not that all later adopters are harmed. It is that the apparent mental-health benefits associated with some earlier mobile-diffusion cohorts do not persist as mobile diffusion reaches later cohorts and the smartphone/social-media environment matures. In some targeted female-depression cells, later cohorts show positive effects, but support is often thin.")
    lines.append("")
    lines.append("A careful paper sentence would be:")
    lines.append("")
    lines.append("> The cohort landscape suggests attenuation of earlier apparent mental-health benefits as mobile diffusion moved into the mature smartphone/social-media period. Most later cohorts are statistically indistinguishable from zero in aggregate designs, while selected female-depression cohorts show positive effects. This pattern is consistent with a change in the social meaning of mobile access, but it is not a clean standalone causal estimate.")
    lines.append("")
    lines.append("## Next Step")
    lines.append("")
    lines.append("If this line remains central, the next regression task should be a deliberately specified DID_021 cohort-landscape design: one threshold, one outcome hierarchy, one set of age/sex cells, and pre-specified cohort bins. The current memo is a synthesis of already-run outputs, not a new estimation design.")
    DOC_MD.write_text("\n".join(lines), encoding="utf-8")


def main() -> None:
    ensure_dirs()
    frames = [load_did002(), load_did006(), load_did008()]
    long = add_classifications(pd.concat(frames, ignore_index=True, sort=False))
    summary = build_summary(long)
    era = load_era_summary()

    female_dep_m100 = pivot_landscape(
        long,
        (long["source"] == "DID_006")
        & (long["outcome"] == "depression")
        & (long["sex"] == "female")
        & (long["age_group"].isin(["20_24", "25_29", "30_34", "35_39"])),
        ["cohort_period", "cohort_era", "n_cohort_countries"],
        "age_group",
    )

    female_dep_thresholds = long[
        (long["source"] == "DID_008")
        & (long["outcome"] == "depression")
        & (long["sex"] == "female")
    ].copy()
    female_dep_thresholds = female_dep_thresholds[
        [
            "threshold",
            "age_group",
            "cohort_period",
            "cohort_era",
            "formatted_effect",
            "beta",
            "se",
            "p_value",
            "ci95_low",
            "ci95_high",
            "n_cohort_countries",
            "n_eff_first_att",
            "effect_class",
            "support_class",
        ]
    ].sort_values(["threshold", "age_group", "cohort_period"])

    allages_m100 = long[long["source"] == "DID_002"].copy()

    write_csv(OUT_LONG, long)
    write_csv(OUT_SUMMARY, summary)
    write_csv(OUT_FEMALE_DEP_M100, female_dep_m100)
    write_csv(OUT_FEMALE_DEP_THRESHOLDS, female_dep_thresholds)
    write_csv(OUT_ALLAGES_M100, allages_m100)
    write_csv(OUT_ERA, era)
    write_memo(long, era)

    summary_json = {
        "inputs": {key: str(path) for key, path in INPUTS.items()},
        "outputs": {
            "long": str(OUT_LONG),
            "summary": str(OUT_SUMMARY),
            "female_depression_m100": str(OUT_FEMALE_DEP_M100),
            "female_depression_thresholds": str(OUT_FEMALE_DEP_THRESHOLDS),
            "allages_m100": str(OUT_ALLAGES_M100),
            "era": str(OUT_ERA),
            "memo": str(DOC_MD),
        },
        "rows": {
            "long": int(len(long)),
            "summary": int(len(summary)),
            "female_depression_m100": int(len(female_dep_m100)),
            "female_depression_thresholds": int(len(female_dep_thresholds)),
            "allages_m100": int(len(allages_m100)),
            "era": int(len(era)),
        },
        "substantive_band_pp": SUBSTANTIVE_BAND_PP,
    }
    SUMMARY_JSON.write_text(json.dumps(summary_json, indent=2), encoding="utf-8")
    print(json.dumps(summary_json, indent=2))


if __name__ == "__main__":
    main()
