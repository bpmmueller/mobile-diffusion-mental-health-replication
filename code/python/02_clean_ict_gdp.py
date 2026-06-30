"""Clean ICT/mobile exposure and GDP source files.

Run from the project root:

    python code/python/02_clean_ict_gdp.py

This script standardizes country-year ICT exposure variables and GDP per
capita. It does not merge them with GBD outcomes.
"""

from __future__ import annotations

import csv
import json
import math
import re
import unicodedata
from collections import Counter
from pathlib import Path
from typing import Dict, Iterable, List, Optional

import openpyxl


PROJECT = Path(__file__).resolve().parents[2]
RAW = PROJECT / "data" / "raw" / "ict_gdp"
DERIVED = PROJECT / "data" / "derived"
LOGS = PROJECT / "outputs" / "logs"
EXPORTS = PROJECT / "outputs" / "regression_exports"

ICT_SOURCE = RAW / "ICT data mobile phone subscriptions.xlsx"
GDP_SOURCE = RAW / "GDP percapita worldbank.xlsx"

ICT_CSV = DERIVED / "ict_exposure_clean.csv"
ICT_DTA = DERIVED / "ict_exposure_clean.dta"
GDP_CSV = DERIVED / "gdp_clean.csv"
GDP_DTA = DERIVED / "gdp_clean.dta"
SUMMARY_JSON = LOGS / "02_clean_ict_gdp_summary.json"
COVERAGE_CSV = EXPORTS / "ict_gdp_coverage_by_variable.csv"


ICT_FIELDS = [
    "source_file",
    "country_raw",
    "iso3",
    "has_iso3",
    "country_key",
    "year",
    "fixed_tel_subs_per100",
    "fixed_broadband_subs_per100",
    "mobile_cell_subs_per100",
    "internet_users_pct",
]

GDP_FIELDS = [
    "source_file",
    "country_raw",
    "iso3",
    "has_iso3",
    "country_key",
    "year",
    "gdp_pc_ppp_2021",
    "ln_gdp_pc_ppp_2021",
]


def repair_text(value: object) -> str:
    if value is None:
        return ""
    return re.sub(r"\s+", " ", str(value).strip())


def country_key(value: object) -> str:
    text = repair_text(value).lower()
    text = unicodedata.normalize("NFKD", text)
    text = "".join(ch for ch in text if not unicodedata.combining(ch))
    text = text.replace("&", " and ")
    text = re.sub(r"[^a-z0-9]+", "_", text)
    return re.sub(r"_+", "_", text).strip("_")


def parse_float(value: object) -> str:
    if value is None or value == "":
        return ""
    try:
        return str(float(value))
    except Exception:
        text = str(value).strip()
        if not text:
            return ""
        try:
            return str(float(text.replace(",", "")))
        except Exception:
            return ""


def parse_year(value: object) -> str:
    try:
        return str(int(float(value)))
    except Exception:
        return ""


def clean_iso3(value: object) -> str:
    text = repair_text(value).upper()
    return text


def has_iso3(value: str) -> str:
    return "1" if value and len(value) == 3 and value.isalpha() else "0"


def iter_sheet(path: Path) -> Iterable[Dict[str, object]]:
    workbook = openpyxl.load_workbook(path, read_only=True, data_only=True)
    sheet = workbook.worksheets[0]
    rows = sheet.iter_rows(values_only=True)
    header = [repair_text(v) for v in next(rows)]
    for values in rows:
        yield {header[i]: values[i] if i < len(values) else "" for i in range(len(header))}


def clean_ict() -> Dict[str, object]:
    rows = []
    duplicate_keys = 0
    seen = set()
    missing = Counter()
    nonmissing = Counter()
    years = []
    countries = set()
    iso3_values = set()

    for row in iter_sheet(ICT_SOURCE):
        iso = clean_iso3(row.get("Code"))
        year = parse_year(row.get("Year"))
        cleaned = {
            "source_file": str(ICT_SOURCE),
            "country_raw": repair_text(row.get("Entity")),
            "iso3": iso,
            "has_iso3": has_iso3(iso),
            "country_key": country_key(row.get("Entity")),
            "year": year,
            "fixed_tel_subs_per100": parse_float(row.get("Fixed telephone subscriptions (per 100 people)")),
            "fixed_broadband_subs_per100": parse_float(row.get("Fixed broadband subscriptions (per 100 people)")),
            "mobile_cell_subs_per100": parse_float(row.get("Mobile cellular subscriptions (per 100 people)")),
            "internet_users_pct": parse_float(row.get("Individuals using the Internet (% of population)")),
        }
        key = (cleaned["country_raw"], cleaned["iso3"], cleaned["year"])
        if key in seen:
            duplicate_keys += 1
        seen.add(key)
        rows.append(cleaned)
        countries.add(cleaned["country_raw"])
        if cleaned["has_iso3"] == "1":
            iso3_values.add(cleaned["iso3"])
        if year:
            years.append(int(year))
        for field in ICT_FIELDS:
            if cleaned[field] == "":
                missing[field] += 1
            else:
                nonmissing[field] += 1

    write_csv(ICT_CSV, ICT_FIELDS, rows)
    try_write_stata(ICT_CSV, ICT_DTA)

    return {
        "source": str(ICT_SOURCE),
        "output_csv": str(ICT_CSV),
        "output_dta": str(ICT_DTA),
        "rows": len(rows),
        "countries": len(countries),
        "iso3_count": len(iso3_values),
        "year_range": [min(years), max(years)] if years else None,
        "duplicate_country_code_year": duplicate_keys,
        "missing": dict(missing),
        "nonmissing": dict(nonmissing),
    }


def clean_gdp() -> Dict[str, object]:
    rows = []
    duplicate_keys = 0
    seen = set()
    missing = Counter()
    nonmissing = Counter()
    years = []
    countries = set()
    iso3_values = set()

    for row in iter_sheet(GDP_SOURCE):
        iso = clean_iso3(row.get("Code"))
        year = parse_year(row.get("Year"))
        gdp = parse_float(row.get("GDP per capita, PPP (constant 2021 international $)"))
        ln_gdp = ""
        if gdp:
            value = float(gdp)
            if value > 0:
                ln_gdp = str(math.log(value))
        cleaned = {
            "source_file": str(GDP_SOURCE),
            "country_raw": repair_text(row.get("Entity")),
            "iso3": iso,
            "has_iso3": has_iso3(iso),
            "country_key": country_key(row.get("Entity")),
            "year": year,
            "gdp_pc_ppp_2021": gdp,
            "ln_gdp_pc_ppp_2021": ln_gdp,
        }
        key = (cleaned["country_raw"], cleaned["iso3"], cleaned["year"])
        if key in seen:
            duplicate_keys += 1
        seen.add(key)
        rows.append(cleaned)
        countries.add(cleaned["country_raw"])
        if cleaned["has_iso3"] == "1":
            iso3_values.add(cleaned["iso3"])
        if year:
            years.append(int(year))
        for field in GDP_FIELDS:
            if cleaned[field] == "":
                missing[field] += 1
            else:
                nonmissing[field] += 1

    write_csv(GDP_CSV, GDP_FIELDS, rows)
    try_write_stata(GDP_CSV, GDP_DTA)

    return {
        "source": str(GDP_SOURCE),
        "output_csv": str(GDP_CSV),
        "output_dta": str(GDP_DTA),
        "rows": len(rows),
        "countries": len(countries),
        "iso3_count": len(iso3_values),
        "year_range": [min(years), max(years)] if years else None,
        "duplicate_country_code_year": duplicate_keys,
        "missing": dict(missing),
        "nonmissing": dict(nonmissing),
    }


def write_csv(path: Path, fields: List[str], rows: List[Dict[str, str]]) -> None:
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)


def try_write_stata(csv_path: Path, dta_path: Path) -> Dict[str, str]:
    try:
        import pandas as pd

        df = pd.read_csv(csv_path)
        df.to_stata(dta_path, write_index=False, version=118)
        return {"status": "success", "path": str(dta_path)}
    except Exception as exc:
        return {"status": "failed", "error": repr(exc)}


def write_coverage(summary: Dict[str, Dict[str, object]]) -> None:
    rows = []
    for source_name, info in summary.items():
        nonmissing = info.get("nonmissing", {})
        missing = info.get("missing", {})
        fields = sorted(set(nonmissing) | set(missing))
        for field in fields:
            rows.append(
                {
                    "source": source_name,
                    "variable": field,
                    "nonmissing": nonmissing.get(field, 0),
                    "missing": missing.get(field, 0),
                }
            )
    with COVERAGE_CSV.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=["source", "variable", "nonmissing", "missing"])
        writer.writeheader()
        writer.writerows(rows)


def main() -> None:
    DERIVED.mkdir(parents=True, exist_ok=True)
    LOGS.mkdir(parents=True, exist_ok=True)
    EXPORTS.mkdir(parents=True, exist_ok=True)

    summary = {
        "ict": clean_ict(),
        "gdp": clean_gdp(),
        "notes": [
            "ICT and GDP are cleaned as separate source files.",
            "Rows without ISO3 codes are preserved and flagged with has_iso3=0.",
            "No interpolation or treatment timing variables are created in this task.",
            "Country harmonization with GBD is deferred to the merge/crosswalk task.",
        ],
    }
    write_coverage({"ict": summary["ict"], "gdp": summary["gdp"]})

    with SUMMARY_JSON.open("w", encoding="utf-8") as handle:
        json.dump(summary, handle, ensure_ascii=False, indent=2)

    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
