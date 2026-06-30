"""Build the country crosswalk and first merged long analysis panel.

Run from the project root:

    python code/python/03_build_country_crosswalk_and_panel.py

The script harmonizes GBD location labels to ISO3 codes, merges GBD outcomes
with ICT exposure and GDP controls by ISO3-year, and writes audit summaries.
It does not create treatment timing, interpolate missing data, or define
regression samples.
"""

from __future__ import annotations

import csv
import json
from pathlib import Path
from typing import Dict, Iterable, Tuple

import pandas as pd


PROJECT = Path(__file__).resolve().parents[2]
DERIVED = PROJECT / "data" / "derived"
ANALYSIS = PROJECT / "data" / "analysis"
LOGS = PROJECT / "outputs" / "logs"
EXPORTS = PROJECT / "outputs" / "regression_exports"

GBD_CSV = DERIVED / "gbd_clean_long.csv"
ICT_CSV = DERIVED / "ict_exposure_clean.csv"
GDP_CSV = DERIVED / "gdp_clean.csv"

CROSSWALK_CSV = DERIVED / "country_crosswalk_gbd_ict_gdp.csv"
CROSSWALK_DTA = DERIVED / "country_crosswalk_gbd_ict_gdp.dta"
PANEL_CSV = ANALYSIS / "analysis_panel_long.csv"
PANEL_DTA = ANALYSIS / "analysis_panel_long.dta"
SUMMARY_JSON = LOGS / "03_country_crosswalk_analysis_panel_summary.json"
UNMATCHED_CSV = EXPORTS / "country_crosswalk_unmatched_gbd.csv"
NO_ICT_GDP_CSV = EXPORTS / "country_crosswalk_no_ict_gdp.csv"
CAUSE_MEASURE_COVERAGE_CSV = EXPORTS / "analysis_panel_coverage_by_cause_measure.csv"
COUNTRY_COVERAGE_CSV = EXPORTS / "analysis_panel_country_coverage.csv"


# Manual country map for GBD location keys that do not exactly match the
# cleaned ICT/GDP country keys. Names are ASCII fallbacks; source names from
# ICT/GDP are used as canonical names whenever an ISO3 match is present there.
MANUAL_COUNTRIES: Dict[str, Tuple[str, str]] = {
    "afeganistao": ("AFG", "Afghanistan"),
    "africa_do_sul": ("ZAF", "South Africa"),
    "alemanha": ("DEU", "Germany"),
    "antigua_e_barbuda": ("ATG", "Antigua and Barbuda"),
    "arabia_saudita": ("SAU", "Saudi Arabia"),
    "argelia": ("DZA", "Algeria"),
    "azerbaijao": ("AZE", "Azerbaijan"),
    "barem": ("BHR", "Bahrain"),
    "belgica": ("BEL", "Belgium"),
    "bermudas": ("BMU", "Bermuda"),
    "bielorrussia": ("BLR", "Belarus"),
    "bosnia_e_herzegovina": ("BIH", "Bosnia and Herzegovina"),
    "botsuana": ("BWA", "Botswana"),
    "brasil": ("BRA", "Brazil"),
    "butao": ("BTN", "Bhutan"),
    "cabo_verde": ("CPV", "Cape Verde"),
    "camaroes": ("CMR", "Cameroon"),
    "camboja": ("KHM", "Cambodia"),
    "catar": ("QAT", "Qatar"),
    "cazaquistao": ("KAZ", "Kazakhstan"),
    "chade": ("TCD", "Chad"),
    "chipre": ("CYP", "Cyprus"),
    "cingapura": ("SGP", "Singapore"),
    "comores": ("COM", "Comoros"),
    "cook_islands": ("COK", "Cook Islands"),
    "coreia_do_norte": ("PRK", "North Korea"),
    "coreia_do_sul": ("KOR", "South Korea"),
    "costa_do_marfim": ("CIV", "Cote d'Ivoire"),
    "croacia": ("HRV", "Croatia"),
    "czech_republic": ("CZE", "Czech Republic"),
    "democratic_republic_of_the_congo": ("COD", "Democratic Republic of Congo"),
    "dinamarca": ("DNK", "Denmark"),
    "djibuti": ("DJI", "Djibouti"),
    "egito": ("EGY", "Egypt"),
    "emirados_arabes_unidos": ("ARE", "United Arab Emirates"),
    "equador": ("ECU", "Ecuador"),
    "eritreia": ("ERI", "Eritrea"),
    "eslovaquia": ("SVK", "Slovakia"),
    "eslovenia": ("SVN", "Slovenia"),
    "espanha": ("ESP", "Spain"),
    "estados_federados_da_micronesia": ("FSM", "Micronesia"),
    "estados_unidos": ("USA", "United States"),
    "etiopia": ("ETH", "Ethiopia"),
    "federated_states_of_micronesia": ("FSM", "Micronesia"),
    "filipinas": ("PHL", "Philippines"),
    "finlandia": ("FIN", "Finland"),
    "franca": ("FRA", "France"),
    "gabao": ("GAB", "Gabon"),
    "gana": ("GHA", "Ghana"),
    "granada": ("GRD", "Grenada"),
    "grecia": ("GRC", "Greece"),
    "groenlandia": ("GRL", "Greenland"),
    "guiana": ("GUY", "Guyana"),
    "guine": ("GIN", "Guinea"),
    "guine-bissau": ("GNB", "Guinea-Bissau"),
    "guine_equatorial": ("GNQ", "Equatorial Guinea"),
    "guinea-bissau": ("GNB", "Guinea-Bissau"),
    "holanda": ("NLD", "Netherlands"),
    "hungria": ("HUN", "Hungary"),
    "iemen": ("YEM", "Yemen"),
    "ilhas_cook": ("COK", "Cook Islands"),
    "ilhas_marianas_do_norte": ("MNP", "Northern Mariana Islands"),
    "ilhas_marshall": ("MHL", "Marshall Islands"),
    "ilhas_salomao": ("SLB", "Solomon Islands"),
    "ilhas_virgens_eua": ("VIR", "United States Virgin Islands"),
    "ira": ("IRN", "Iran"),
    "iraque": ("IRQ", "Iraq"),
    "irlanda": ("IRL", "Ireland"),
    "islandia": ("ISL", "Iceland"),
    "italia": ("ITA", "Italy"),
    "japao": ("JPN", "Japan"),
    "jordania": ("JOR", "Jordan"),
    "lesoto": ("LSO", "Lesotho"),
    "letonia": ("LVA", "Latvia"),
    "libano": ("LBN", "Lebanon"),
    "libia": ("LBY", "Libya"),
    "lituania": ("LTU", "Lithuania"),
    "luxemburgo": ("LUX", "Luxembourg"),
    "macedonia": ("MKD", "North Macedonia"),
    "malasia": ("MYS", "Malaysia"),
    "maldivas": ("MDV", "Maldives"),
    "marrocos": ("MAR", "Morocco"),
    "mauricio": ("MUS", "Mauritius"),
    "mianmar": ("MMR", "Myanmar"),
    "mocambique": ("MOZ", "Mozambique"),
    "moldavia": ("MDA", "Moldova"),
    "niue": ("NIU", "Niue"),
    "noruega": ("NOR", "Norway"),
    "nova_zelandia": ("NZL", "New Zealand"),
    "oma": ("OMN", "Oman"),
    "palestina": ("PSE", "Palestine"),
    "papua-nova_guine": ("PNG", "Papua New Guinea"),
    "paquistao": ("PAK", "Pakistan"),
    "paraguai": ("PRY", "Paraguay"),
    "polonia": ("POL", "Poland"),
    "porto_rico": ("PRI", "Puerto Rico"),
    "quenia": ("KEN", "Kenya"),
    "quirguistao": ("KGZ", "Kyrgyzstan"),
    "quiribati": ("KIR", "Kiribati"),
    "reino_unido": ("GBR", "United Kingdom"),
    "republica_centro-africana": ("CAF", "Central African Republic"),
    "republica_democratica_do_congo": ("COD", "Democratic Republic of Congo"),
    "republica_dominicana": ("DOM", "Dominican Republic"),
    "republica_tcheca": ("CZE", "Czech Republic"),
    "romenia": ("ROU", "Romania"),
    "ruanda": ("RWA", "Rwanda"),
    "russian_federation": ("RUS", "Russia"),
    "samoa_americana": ("ASM", "American Samoa"),
    "santa_lucia": ("LCA", "Saint Lucia"),
    "sao_cristovao_e_nevis": ("KNA", "Saint Kitts and Nevis"),
    "sao_tome_e_principe": ("STP", "Sao Tome and Principe"),
    "sao_vicente_e_granadinas": ("VCT", "Saint Vincent and the Grenadines"),
    "serra_leoa": ("SLE", "Sierra Leone"),
    "servia": ("SRB", "Serbia"),
    "siria": ("SYR", "Syria"),
    "suazilandia": ("SWZ", "Eswatini"),
    "sudao": ("SDN", "Sudan"),
    "sudao_do_sul": ("SSD", "South Sudan"),
    "suecia": ("SWE", "Sweden"),
    "suica": ("CHE", "Switzerland"),
    "swaziland": ("SWZ", "Eswatini"),
    "tailandia": ("THA", "Thailand"),
    "taiwan": ("TWN", "Taiwan"),
    "taiwan_province_of_china": ("TWN", "Taiwan"),
    "tajiquistao": ("TJK", "Tajikistan"),
    "the_bahamas": ("BHS", "Bahamas"),
    "the_gambia": ("GMB", "Gambia"),
    "timor-leste": ("TLS", "Timor-Leste"),
    "tokelau": ("TKL", "Tokelau"),
    "trinidad_e_tobago": ("TTO", "Trinidad and Tobago"),
    "turcomenistao": ("TKM", "Turkmenistan"),
    "turquia": ("TUR", "Turkey"),
    "ucrania": ("UKR", "Ukraine"),
    "uruguai": ("URY", "Uruguay"),
    "uzbequistao": ("UZB", "Uzbekistan"),
    "vietna": ("VNM", "Vietnam"),
    "virgin_islands_u_s": ("VIR", "United States Virgin Islands"),
    "zimbabue": ("ZWE", "Zimbabwe"),
}


def strict_iso_mask(df: pd.DataFrame) -> pd.Series:
    return df["has_iso3"].astype(str).eq("1") & df["iso3"].astype(str).str.fullmatch(r"[A-Z]{3}")


def one_row_by_key(df: pd.DataFrame, key_col: str) -> pd.DataFrame:
    return df.sort_values([key_col, "iso3"]).drop_duplicates(key_col, keep="first")


def source_lookups(df: pd.DataFrame) -> Tuple[Dict[str, dict], Dict[str, dict]]:
    strict = df.loc[strict_iso_mask(df), ["country_key", "country_raw", "iso3"]].drop_duplicates()
    by_key = one_row_by_key(strict, "country_key").set_index("country_key").to_dict("index")
    by_iso = one_row_by_key(strict, "iso3").set_index("iso3").to_dict("index")
    return by_key, by_iso


def join_values(values: Iterable[object]) -> str:
    clean = sorted({str(value) for value in values if pd.notna(value) and str(value) != ""})
    return " | ".join(clean)


def data_status(has_ict: bool, has_gdp: bool) -> str:
    if has_ict and has_gdp:
        return "ict_gdp"
    if has_ict:
        return "ict_only"
    if has_gdp:
        return "gdp_only"
    return "no_ict_gdp"


def resolve_country(
    location_key: str,
    ict_by_key: Dict[str, dict],
    gdp_by_key: Dict[str, dict],
) -> Tuple[str, str, str, str]:
    ict_key_info = ict_by_key.get(location_key)
    gdp_key_info = gdp_by_key.get(location_key)

    if ict_key_info and gdp_key_info:
        ict_iso = str(ict_key_info["iso3"])
        gdp_iso = str(gdp_key_info["iso3"])
        if ict_iso == gdp_iso:
            return ict_iso, "exact_key_ict_gdp", "", ""
        return ict_iso, "exact_key_conflict", "", f"ICT ISO3 {ict_iso}; GDP ISO3 {gdp_iso}"

    if ict_key_info:
        return str(ict_key_info["iso3"]), "exact_key_ict", "", ""

    if gdp_key_info:
        return str(gdp_key_info["iso3"]), "exact_key_gdp", "", ""

    if location_key in MANUAL_COUNTRIES:
        iso3, country_name = MANUAL_COUNTRIES[location_key]
        return iso3, "manual_iso3", country_name, ""

    return "", "unmapped", "", "No exact or manual match"


def build_crosswalk(gbd: pd.DataFrame, ict: pd.DataFrame, gdp: pd.DataFrame) -> pd.DataFrame:
    ict_by_key, ict_by_iso = source_lookups(ict)
    gdp_by_key, gdp_by_iso = source_lookups(gdp)

    gbd_locations = (
        gbd.groupby("location_key", dropna=False)
        .agg(
            gbd_location_raw_examples=("location_raw", join_values),
            gbd_source_groups=("source_group", join_values),
            gbd_causes=("cause_std", join_values),
            gbd_measures=("measure_std", join_values),
            gbd_rows=("location_key", "size"),
        )
        .reset_index()
        .rename(columns={"location_key": "gbd_location_key"})
        .sort_values("gbd_location_key")
    )

    rows = []
    for record in gbd_locations.to_dict("records"):
        key = str(record["gbd_location_key"])
        iso3, method, manual_country, note = resolve_country(key, ict_by_key, gdp_by_key)
        ict_info = ict_by_iso.get(iso3, {}) if iso3 else {}
        gdp_info = gdp_by_iso.get(iso3, {}) if iso3 else {}
        has_ict = bool(ict_info)
        has_gdp = bool(gdp_info)
        canonical_country = (
            str(gdp_info.get("country_raw"))
            if has_gdp
            else str(ict_info.get("country_raw"))
            if has_ict
            else manual_country
        )

        rows.append(
            {
                **record,
                "iso3": iso3,
                "canonical_country": canonical_country,
                "ict_country_key": str(ict_info.get("country_key", "")),
                "ict_country_raw": str(ict_info.get("country_raw", "")),
                "gdp_country_key": str(gdp_info.get("country_key", "")),
                "gdp_country_raw": str(gdp_info.get("country_raw", "")),
                "has_ict_country": 1 if has_ict else 0,
                "has_gdp_country": 1 if has_gdp else 0,
                "country_data_status": data_status(has_ict, has_gdp),
                "country_match_method": method,
                "manual_country_name": manual_country,
                "crosswalk_note": note,
            }
        )

    return pd.DataFrame(rows)


def country_year_frame(df: pd.DataFrame, keep_vars: list[str], flag_name: str) -> pd.DataFrame:
    strict = df.loc[strict_iso_mask(df), ["iso3", "year", *keep_vars]].copy()
    strict["year"] = strict["year"].astype(int)
    duplicates = strict.duplicated(["iso3", "year"], keep=False)
    if duplicates.any():
        sample = strict.loc[duplicates, ["iso3", "year"]].drop_duplicates().head(20)
        raise ValueError(f"Duplicate ISO3-year rows in source: {sample.to_dict('records')}")
    strict[flag_name] = 1
    return strict


def nonmissing_count(series: pd.Series) -> int:
    return int(series.notna().sum())


def write_stata(df: pd.DataFrame, path: Path) -> Dict[str, str]:
    try:
        df.to_stata(path, write_index=False, version=118)
        return {"status": "success", "path": str(path)}
    except Exception as exc:
        return {"status": "failed", "error": repr(exc)}


def write_crosswalk_exports(crosswalk: pd.DataFrame) -> None:
    crosswalk.to_csv(CROSSWALK_CSV, index=False, encoding="utf-8")
    write_stata(crosswalk, CROSSWALK_DTA)

    crosswalk.loc[crosswalk["country_match_method"].eq("unmapped")].to_csv(
        UNMATCHED_CSV, index=False, encoding="utf-8"
    )
    crosswalk.loc[crosswalk["country_data_status"].eq("no_ict_gdp")].to_csv(
        NO_ICT_GDP_CSV, index=False, encoding="utf-8"
    )


def build_panel(gbd: pd.DataFrame, crosswalk: pd.DataFrame, ict: pd.DataFrame, gdp: pd.DataFrame) -> pd.DataFrame:
    panel = gbd.rename(
        columns={
            "location_key": "gbd_location_key",
            "location_raw": "gbd_location_raw",
            "source_file": "gbd_source_file",
        }
    ).copy()
    panel["year"] = panel["year"].astype(int)

    crosswalk_vars = [
        "gbd_location_key",
        "iso3",
        "canonical_country",
        "has_ict_country",
        "has_gdp_country",
        "country_data_status",
        "country_match_method",
        "ict_country_key",
        "gdp_country_key",
    ]
    panel = panel.merge(crosswalk[crosswalk_vars], on="gbd_location_key", how="left", validate="many_to_one")

    ict_year = country_year_frame(
        ict,
        [
            "fixed_tel_subs_per100",
            "fixed_broadband_subs_per100",
            "mobile_cell_subs_per100",
            "internet_users_pct",
        ],
        "ict_year_in_source",
    )
    gdp_year = country_year_frame(
        gdp,
        ["gdp_pc_ppp_2021", "ln_gdp_pc_ppp_2021"],
        "gdp_year_in_source",
    )

    panel = panel.merge(ict_year, on=["iso3", "year"], how="left", validate="many_to_one")
    panel = panel.merge(gdp_year, on=["iso3", "year"], how="left", validate="many_to_one")

    for field in ["has_ict_country", "has_gdp_country", "ict_year_in_source", "gdp_year_in_source"]:
        panel[field] = panel[field].fillna(0).astype(int)

    return panel


def write_coverage_exports(panel: pd.DataFrame) -> None:
    coverage = (
        panel.groupby(["cause_std", "measure_std"], dropna=False)
        .agg(
            rows=("cause_std", "size"),
            iso3_countries=("iso3", lambda s: int(s.replace("", pd.NA).dropna().nunique())),
            gbd_locations=("gbd_location_key", "nunique"),
            min_year=("year", "min"),
            max_year=("year", "max"),
            rows_with_ict_year=("ict_year_in_source", "sum"),
            rows_with_mobile=("mobile_cell_subs_per100", nonmissing_count),
            rows_with_internet=("internet_users_pct", nonmissing_count),
            rows_with_broadband=("fixed_broadband_subs_per100", nonmissing_count),
            rows_with_gdp=("gdp_pc_ppp_2021", nonmissing_count),
        )
        .reset_index()
    )
    coverage.to_csv(CAUSE_MEASURE_COVERAGE_CSV, index=False, encoding="utf-8")

    country_coverage = (
        panel.groupby(["iso3", "canonical_country"], dropna=False)
        .agg(
            rows=("iso3", "size"),
            gbd_locations=("gbd_location_key", "nunique"),
            min_year=("year", "min"),
            max_year=("year", "max"),
            causes=("cause_std", join_values),
            measures=("measure_std", join_values),
            rows_with_ict_year=("ict_year_in_source", "sum"),
            rows_with_mobile=("mobile_cell_subs_per100", nonmissing_count),
            rows_with_gdp=("gdp_pc_ppp_2021", nonmissing_count),
        )
        .reset_index()
        .sort_values(["canonical_country", "iso3"])
    )
    country_coverage.to_csv(COUNTRY_COVERAGE_CSV, index=False, encoding="utf-8")


def panel_summary(panel: pd.DataFrame, crosswalk: pd.DataFrame, dta_status: Dict[str, str]) -> Dict[str, object]:
    analysis_keys = ["iso3", "year", "sex_std", "age_std", "cause_std", "measure_std", "metric_std"]
    mapped = panel["iso3"].fillna("").ne("")
    duplicate_analysis_keys = int(panel.loc[mapped].duplicated(analysis_keys, keep=False).sum())

    return {
        "outputs": {
            "crosswalk_csv": str(CROSSWALK_CSV),
            "crosswalk_dta": str(CROSSWALK_DTA),
            "panel_csv": str(PANEL_CSV),
            "panel_dta": str(PANEL_DTA),
            "unmatched_crosswalk": str(UNMATCHED_CSV),
            "no_ict_gdp_crosswalk": str(NO_ICT_GDP_CSV),
            "coverage_by_cause_measure": str(CAUSE_MEASURE_COVERAGE_CSV),
            "country_coverage": str(COUNTRY_COVERAGE_CSV),
        },
        "panel_dta_export": dta_status,
        "crosswalk_rows": int(len(crosswalk)),
        "crosswalk_match_methods": crosswalk["country_match_method"].value_counts().sort_index().to_dict(),
        "country_data_status": crosswalk["country_data_status"].value_counts().sort_index().to_dict(),
        "unmapped_gbd_locations": int(crosswalk["country_match_method"].eq("unmapped").sum()),
        "gbd_locations_without_ict_or_gdp": int(crosswalk["country_data_status"].eq("no_ict_gdp").sum()),
        "panel_rows": int(len(panel)),
        "panel_iso3_countries": int(panel.loc[mapped, "iso3"].nunique()),
        "panel_rows_with_ict_year": int(panel["ict_year_in_source"].sum()),
        "panel_rows_with_gdp_year": int(panel["gdp_year_in_source"].sum()),
        "nonmissing_panel_values": {
            "mobile_cell_subs_per100": nonmissing_count(panel["mobile_cell_subs_per100"]),
            "internet_users_pct": nonmissing_count(panel["internet_users_pct"]),
            "fixed_broadband_subs_per100": nonmissing_count(panel["fixed_broadband_subs_per100"]),
            "fixed_tel_subs_per100": nonmissing_count(panel["fixed_tel_subs_per100"]),
            "gdp_pc_ppp_2021": nonmissing_count(panel["gdp_pc_ppp_2021"]),
            "ln_gdp_pc_ppp_2021": nonmissing_count(panel["ln_gdp_pc_ppp_2021"]),
        },
        "duplicate_analysis_keys_after_iso_mapping": duplicate_analysis_keys,
        "notes": [
            "The panel is a long merge file, not an estimation sample.",
            "Countries are preserved when ICT or GDP is missing.",
            "No interpolation, treatment timing, thresholds, or regressions are created here.",
            "GBD uncertainty fields val, upper, and lower are preserved.",
        ],
    }


def main() -> None:
    DERIVED.mkdir(parents=True, exist_ok=True)
    ANALYSIS.mkdir(parents=True, exist_ok=True)
    LOGS.mkdir(parents=True, exist_ok=True)
    EXPORTS.mkdir(parents=True, exist_ok=True)

    print("Reading clean inputs...", flush=True)
    gbd = pd.read_csv(GBD_CSV)
    ict = pd.read_csv(ICT_CSV)
    gdp = pd.read_csv(GDP_CSV)

    print("Building country crosswalk...", flush=True)
    crosswalk = build_crosswalk(gbd, ict, gdp)
    write_crosswalk_exports(crosswalk)

    print("Building merged long panel...", flush=True)
    panel = build_panel(gbd, crosswalk, ict, gdp)
    panel.to_csv(PANEL_CSV, index=False, encoding="utf-8", quoting=csv.QUOTE_MINIMAL)

    print("Writing optional Stata .dta export...", flush=True)
    dta_status = write_stata(panel, PANEL_DTA)

    write_coverage_exports(panel)
    summary = panel_summary(panel, crosswalk, dta_status)

    with SUMMARY_JSON.open("w", encoding="utf-8") as handle:
        json.dump(summary, handle, ensure_ascii=False, indent=2)

    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
