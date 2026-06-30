"""Build a clean long-format GBD outcome dataset.

Run from the project root:

    python code/python/01_clean_gbd_long.py

The script reads external IHME/GBD source exports, keeps comparable percent
metrics, standardizes labels, preserves val/upper/lower, and writes a clean
long dataset plus QA summaries.
"""

from __future__ import annotations

import csv
import json
import re
import unicodedata
from collections import Counter, defaultdict
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, Iterable, Iterator, List, Optional, Tuple

import openpyxl


PROJECT = Path(__file__).resolve().parents[2]
RAW = PROJECT / "data" / "raw" / "gbd"
DERIVED = PROJECT / "data" / "derived"
LOGS = PROJECT / "outputs" / "logs"
EXPORTS = PROJECT / "outputs" / "regression_exports"

OUT_CSV = DERIVED / "gbd_clean_long.csv"
OUT_DTA = DERIVED / "gbd_clean_long.dta"
OUT_SUMMARY = LOGS / "01_clean_gbd_long_summary.json"
OUT_COUNTS = EXPORTS / "gbd_clean_counts_by_source_cause_measure.csv"


@dataclass(frozen=True)
class Source:
    source_group: str
    path: Path


SOURCES: List[Source] = [
    Source(
        "depression_all_ages_split",
        RAW / "GBD data all ages file 1 20250709.csv",
    ),
    Source(
        "depression_all_ages_split",
        RAW / "GBD data all ages file 2 20250709.csv",
    ),
    Source(
        "anxiety_selfharm",
        RAW / "Anxiety selfharm data Full 20250803.xlsx",
    ),
    Source(
        "placebo",
        RAW / "placebo" / "IHME data file #1.xlsx",
    ),
    Source(
        "placebo",
        RAW / "placebo" / "IHME data file #2.xlsx",
    ),
    Source(
        "placebo",
        RAW / "placebo" / "IHME data file #3.xlsx",
    ),
    Source(
        "placebo",
        RAW / "placebo" / "IHME data file #4.xlsx",
    ),
    Source(
        "placebo",
        RAW / "placebo" / "IHME data file #5.xlsx",
    ),
]


OUTPUT_FIELDS = [
    "source_group",
    "source_file",
    "outcome_family",
    "location_raw",
    "location_key",
    "year",
    "sex_raw",
    "sex_std",
    "age_raw",
    "age_std",
    "age_start",
    "age_end",
    "cause_raw",
    "cause_std",
    "measure_raw",
    "measure_std",
    "metric_raw",
    "metric_std",
    "val",
    "upper",
    "lower",
]


def repair_text(value: object) -> str:
    if value is None:
        return ""
    text = str(value).strip()
    if not text:
        return ""

    # Repair common UTF-8-as-Latin-1 mojibake.
    for enc in ("latin1", "cp1252"):
        try:
            fixed = text.encode(enc).decode("utf-8")
        except Exception:
            continue
        if fixed and fixed.count("Ã") < text.count("Ã"):
            text = fixed
            break

    # Repair a few box-drawing mojibake fragments seen in Excel exports.
    replacements = {
        "├ú": "ã",
        "├ó": "â",
        "├¬": "ê",
        "├®": "é",
        "├│": "ó",
        "├┤": "ô",
        "├║": "ú",
        "├í": "á",
        "├¡": "í",
        "├Á": "õ",
        "├º": "ç",
        "├ü": "Á",
        "├ç": "Ç",
    }
    for bad, good in replacements.items():
        text = text.replace(bad, good)

    return re.sub(r"\s+", " ", text).strip()


def norm_key(value: object) -> str:
    text = repair_text(value).lower()
    text = unicodedata.normalize("NFKD", text)
    text = "".join(ch for ch in text if not unicodedata.combining(ch))
    text = text.replace("–", "-").replace("—", "-")
    text = re.sub(r"[^a-z0-9+<>\- ]+", " ", text)
    return re.sub(r"\s+", " ", text).strip()


def parse_number(value: object) -> str:
    if value is None or value == "":
        return ""
    text = str(value).strip()
    try:
        return str(float(text))
    except Exception:
        return text


def standardize_measure(value: object) -> str:
    key = norm_key(value)
    if "preval" in key:
        return "prevalence"
    if "incid" in key:
        return "incidence"
    return "other"


def standardize_metric(value: object) -> str:
    key = norm_key(value)
    if "percent" in key:
        return "percent"
    if "taxa" in key or "rate" in key:
        return "rate"
    if "numero" in key or "number" in key:
        return "number"
    return "other"


def standardize_sex(value: object) -> str:
    key = norm_key(value)
    if key in {"both", "ambos"}:
        return "both"
    if key in {"male", "masculino"}:
        return "male"
    if key in {"female", "feminino"}:
        return "female"
    return "other"


def standardize_cause(value: object) -> str:
    key = norm_key(value)
    if "depress" in key:
        return "depression"
    if "anxiety" in key or "ansiedade" in key:
        return "anxiety"
    if ("self" in key and "harm" in key) or "autoagress" in key or "autoles" in key:
        return "self_harm"
    if "schizo" in key or "esquiz" in key:
        return "schizophrenia"
    if "unintent" in key or "intencion" in key:
        return "unintentional_injuries"
    return "other"


def outcome_family(cause_std: str) -> str:
    if cause_std in {"depression", "anxiety"}:
        return "primary_candidate"
    if cause_std == "self_harm":
        return "secondary_candidate"
    if cause_std in {"schizophrenia", "unintentional_injuries"}:
        return "placebo_candidate"
    return "other"


def standardize_age(value: object) -> Tuple[str, str, str]:
    raw = repair_text(value)
    key = norm_key(raw)
    if key in {"all ages", "todas as idades"}:
        return "all_ages", "", ""
    if key in {"<70 years", "<70 anos"} or key.startswith("<70"):
        return "under_70", "0", "69"
    if "70+" in key:
        return "70_plus", "70", ""

    match = re.search(r"(\d+)\s*-\s*(\d+)", key)
    if match:
        start, end = match.group(1), match.group(2)
        return f"{start}_{end}", start, end

    return key.replace(" ", "_"), "", ""


def iter_csv_rows(path: Path) -> Iterator[Dict[str, object]]:
    with path.open(newline="", encoding="utf-8-sig", errors="replace") as handle:
        reader = csv.DictReader(handle)
        for row in reader:
            yield {str(k).lower(): v for k, v in row.items()}


def iter_xlsx_rows(path: Path) -> Iterator[Dict[str, object]]:
    workbook = openpyxl.load_workbook(path, read_only=True, data_only=True)
    sheet = workbook.worksheets[0]
    rows = sheet.iter_rows(values_only=True)
    header = [repair_text(value).lower() for value in next(rows)]
    for values in rows:
        yield {header[i]: values[i] if i < len(values) else "" for i in range(len(header))}


def iter_source_rows(source: Source) -> Iterator[Dict[str, object]]:
    if source.path.suffix.lower() == ".csv":
        yield from iter_csv_rows(source.path)
    elif source.path.suffix.lower() in {".xlsx", ".xlsm"}:
        yield from iter_xlsx_rows(source.path)
    else:
        raise ValueError(f"Unsupported source type: {source.path}")


def clean_row(source: Source, row: Dict[str, object]) -> Tuple[Optional[Dict[str, str]], str]:
    cause_raw = repair_text(row.get("cause"))
    measure_raw = repair_text(row.get("measure"))
    metric_raw = repair_text(row.get("metric"))
    sex_raw = repair_text(row.get("sex"))
    age_raw = repair_text(row.get("age"))

    cause_std = standardize_cause(cause_raw)
    measure_std = standardize_measure(measure_raw)
    metric_std = standardize_metric(metric_raw)
    sex_std = standardize_sex(sex_raw)
    age_std, age_start, age_end = standardize_age(age_raw)

    if cause_std not in {
        "depression",
        "anxiety",
        "self_harm",
        "schizophrenia",
        "unintentional_injuries",
    }:
        return None, "skip_cause"
    if measure_std not in {"prevalence", "incidence"}:
        return None, "skip_measure"
    if metric_std != "percent":
        return None, "skip_metric"

    # Known source limitation: anxiety/self-harm source provides prevalence only.
    if source.source_group == "anxiety_selfharm" and measure_std != "prevalence":
        return None, "skip_source_measure"

    try:
        year = str(int(float(row.get("year", ""))))
    except Exception:
        return None, "skip_year"

    cleaned = {
        "source_group": source.source_group,
        "source_file": str(source.path),
        "outcome_family": outcome_family(cause_std),
        "location_raw": repair_text(row.get("location")),
        "location_key": norm_key(row.get("location")).replace(" ", "_"),
        "year": year,
        "sex_raw": sex_raw,
        "sex_std": sex_std,
        "age_raw": age_raw,
        "age_std": age_std,
        "age_start": age_start,
        "age_end": age_end,
        "cause_raw": cause_raw,
        "cause_std": cause_std,
        "measure_raw": measure_raw,
        "measure_std": measure_std,
        "metric_raw": metric_raw,
        "metric_std": metric_std,
        "val": parse_number(row.get("val")),
        "upper": parse_number(row.get("upper")),
        "lower": parse_number(row.get("lower")),
    }
    return cleaned, "keep"


def write_counts_csv(counts: Counter) -> None:
    with OUT_COUNTS.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.writer(handle)
        writer.writerow(["source_group", "cause_std", "measure_std", "metric_std", "rows"])
        for (source_group, cause_std, measure_std, metric_std), rows in sorted(counts.items()):
            writer.writerow([source_group, cause_std, measure_std, metric_std, rows])


def try_write_stata(csv_path: Path, dta_path: Path, summary: Dict[str, object]) -> None:
    try:
        import pandas as pd

        df = pd.read_csv(csv_path)
        df.to_stata(dta_path, write_index=False, version=118)
        summary["stata_export"] = {"status": "success", "path": str(dta_path)}
    except Exception as exc:  # Keep CSV as the canonical artifact if DTA export fails.
        summary["stata_export"] = {"status": "failed", "error": repr(exc)}


def main() -> None:
    DERIVED.mkdir(parents=True, exist_ok=True)
    LOGS.mkdir(parents=True, exist_ok=True)
    EXPORTS.mkdir(parents=True, exist_ok=True)

    rows_read = Counter()
    rows_kept = Counter()
    rows_skipped = Counter()
    counts_by_source_cause_measure = Counter()
    years_by_cause: Dict[str, List[int]] = defaultdict(list)
    locations_by_cause: Dict[str, set] = defaultdict(set)
    sex_by_cause = Counter()
    age_by_cause = Counter()
    seen_keys = set()
    duplicate_keys = 0

    with OUT_CSV.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=OUTPUT_FIELDS)
        writer.writeheader()

        for source in SOURCES:
            if not source.path.exists():
                raise FileNotFoundError(source.path)

            print(f"Reading {source.source_group}: {source.path}", flush=True)
            for raw_row in iter_source_rows(source):
                rows_read[source.source_group] += 1
                cleaned, status = clean_row(source, raw_row)
                if status != "keep" or cleaned is None:
                    rows_skipped[(source.source_group, status)] += 1
                    continue

                key = (
                    cleaned["location_raw"],
                    cleaned["year"],
                    cleaned["sex_std"],
                    cleaned["age_std"],
                    cleaned["cause_std"],
                    cleaned["measure_std"],
                    cleaned["metric_std"],
                )
                if key in seen_keys:
                    duplicate_keys += 1
                    rows_skipped[(source.source_group, "skip_duplicate_key")] += 1
                    continue
                seen_keys.add(key)

                writer.writerow(cleaned)
                rows_kept[source.source_group] += 1
                counts_by_source_cause_measure[
                    (
                        cleaned["source_group"],
                        cleaned["cause_std"],
                        cleaned["measure_std"],
                        cleaned["metric_std"],
                    )
                ] += 1
                try:
                    years_by_cause[cleaned["cause_std"]].append(int(cleaned["year"]))
                except Exception:
                    pass
                locations_by_cause[cleaned["cause_std"]].add(cleaned["location_raw"])
                sex_by_cause[(cleaned["cause_std"], cleaned["sex_std"])] += 1
                age_by_cause[(cleaned["cause_std"], cleaned["age_std"])] += 1

    write_counts_csv(counts_by_source_cause_measure)

    summary = {
        "output_csv": str(OUT_CSV),
        "output_dta": str(OUT_DTA),
        "rows_read": dict(rows_read),
        "rows_kept": dict(rows_kept),
        "rows_skipped": {f"{k[0]}:{k[1]}": v for k, v in rows_skipped.items()},
        "duplicate_keys_skipped": duplicate_keys,
        "counts_by_source_cause_measure": {
            "|".join(k): v for k, v in counts_by_source_cause_measure.items()
        },
        "year_ranges_by_cause": {
            cause: [min(years), max(years)] for cause, years in years_by_cause.items() if years
        },
        "locations_by_cause": {cause: len(values) for cause, values in locations_by_cause.items()},
        "sex_counts_by_cause": {"|".join(k): v for k, v in sex_by_cause.items()},
        "age_counts_by_cause": {"|".join(k): v for k, v in age_by_cause.items()},
        "notes": [
            "Canonical clean file keeps percent metric only.",
            "Depression includes prevalence and incidence.",
            "Anxiety and self-harm source includes prevalence only.",
            "Placebo sources include prevalence only in this build.",
            "upper/lower are preserved when available.",
        ],
    }

    print("Writing optional Stata .dta export...", flush=True)
    try_write_stata(OUT_CSV, OUT_DTA, summary)

    with OUT_SUMMARY.open("w", encoding="utf-8") as handle:
        json.dump(summary, handle, ensure_ascii=False, indent=2)

    print(json.dumps(summary, ensure_ascii=False, indent=2)[:8000])


if __name__ == "__main__":
    main()
