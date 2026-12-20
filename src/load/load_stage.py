"""Load existing parsed CSVs into PostgreSQL STAGE. No source parsing or ODS transforms."""
import argparse
import csv
import hashlib
import io
import json
import logging
import os
import zipfile
from collections import Counter, defaultdict
from decimal import Decimal
from getpass import getpass
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TREASURY = """year treasury_code section_code section_label executed_rub approved_rub
execution_status plan_status source_report_date source_archive source_inner_archive source_file
source_sheet source_row execution_column plan_column source_sha256 source_region_label
source_financial_authority source_oktmo""".split()
ROSSTAT = """region year population_year_end_thousand population_annual_mean_thousand urban_share_pct
below_working_age_pct above_working_age_pct cpi_dec_dec_pct fixed_basket_rub
fixed_basket_relative_rf_pct grp_per_capita_rub land_area_km2_2021 density_land_2021_person_km2
age_0_17_pct age_65_plus_pct cpi_annual_average_pct""".split()
SPECS = {
    "treasury": ("treasury_expenses.csv", TREASURY, 5100),
    "rosstat": ("regional_panel_2021_2024.csv", ROSSTAT, 340),
}
SECTIONS = {f"{i:02}00" for i in range(1, 15)} | {"TOTAL"}
YEARS = {str(y) for y in range(2021, 2025)}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_input(path, source):
    """Hash the exact CSV member bytes, not outer ZIP metadata."""
    member = SPECS[source][0]
    if path.suffix.lower() == ".zip":
        with zipfile.ZipFile(path) as archive:
            matches = [n for n in archive.namelist() if n.rsplit("/", 1)[-1] == member]
            require(len(matches) == 1, f"{path.name}: expected exactly one {member}")
            return archive.read(matches[0]), f"{path.name}!{matches[0]}"
    return path.read_bytes(), path.name


def parse_csv(data, source):
    _, fields, expected = SPECS[source]
    with io.StringIO(data.decode("utf-8-sig"), newline="") as stream:
        reader = csv.reader(stream, strict=True)
        require(next(reader, None) == fields, f"{source}: CSV header does not match expected columns")
        rows = []
        for number, row in enumerate(reader, 2):
            require(len(row) == len(fields), f"{source}: CSV record {number} has wrong width")
            rows.append(dict(zip(fields, row)))
    require(len(rows) == expected, f"{source}: expected {expected} records, got {len(rows)}")
    return rows


def number(text):
    if text == "":
        return None
    n = Decimal(text)
    require(n.is_finite(), f"Nonfinite numeric value: {text}")
    return n


def validate(rows, source):
    """Independent CSV-only preflight; SQL repeats the essential checks after COPY."""
    region_field = "treasury_code" if source == "treasury" else "region"
    keys = [(r["year"], r[region_field], r["section_code"] if source == "treasury" else "") for r in rows]
    require(len(keys) == len(set(keys)), f"{source}: duplicate business key")
    require({k[0] for k in keys} == YEARS, f"{source}: years")
    region_sets = {y: {k[1] for k in keys if k[0] == y} for y in YEARS}
    first = region_sets["2021"]
    require(len(first) == 85 and "" not in first and all(v == first for v in region_sets.values()), f"{source}: regional panel")
    if source == "treasury":
        grouped = defaultdict(dict)
        for r in rows:
            require(r["source_report_date"] == f"{int(r['year'])+1}-01-01", "Report date mismatch")
            require(len(r["treasury_code"]) == 2 and r["treasury_code"].isascii() and r["treasury_code"].isdigit(), "Invalid code")
            for amount, status in (("executed_rub", "execution_status"), ("approved_rub", "plan_status")):
                n = number(r[amount])
                require(r[status] in {"reported","blank","absent_row"}, "Unknown amount status")
                require((n is not None) == (r[status] == "reported"), "Amount/status mismatch")
                require((not r["source_row"]) == (r[status] == "absent_row"), "Source row/status mismatch")
                if n is not None:
                    require(n == n.quantize(Decimal(".01")) and abs(n) < Decimal("1e18"), "Invalid amount precision")
            grouped[(r["year"],r["treasury_code"])][r["section_code"]] = r
        for key, group in grouped.items():
            require(set(group) == SECTIONS, f"{key}: incomplete sections")
            for col in ("executed_rub","approved_rub"):
                total = number(group["TOTAL"][col])
                section_sum = sum((number(r[col]) for k,r in group.items() if k != "TOTAL" and r[col] != ""), Decimal(0))
                require(total is not None and total == section_sum, f"{key}: {col} reconciliation")
    else:
        full = ["cpi_dec_dec_pct","fixed_basket_rub","fixed_basket_relative_rf_pct","grp_per_capita_rub","land_area_km2_2021"]
        early = ["population_year_end_thousand","population_annual_mean_thousand","urban_share_pct","below_working_age_pct","above_working_age_pct"]
        for r in rows:
            for field in ROSSTAT[2:]:
                number(r[field])
            required = full + (early if r["year"] != "2024" else []) + (["density_land_2021_person_km2"] if r["year"] == "2021" else [])
            require(all(r[f] != "" for f in required), f"{r['region']}/{r['year']}: required values absent")
    return {"source": source, "rows": len(rows), "regions": len(first),
            "year_counts": dict(sorted(Counter(r["year"] for r in rows).items())),
            "null_counts": {f: sum(r[f] == "" for r in rows) for f in SPECS[source][1]}}


def connection():
    import psycopg
    from dotenv import load_dotenv
    load_dotenv(ROOT / ".env")
    options = dict(host=os.getenv("PGHOST","localhost"), port=os.getenv("PGPORT","5432"),
                   dbname=os.getenv("PGDATABASE","budget_patterns"), user=os.getenv("PGUSER","postgres"),
                   connect_timeout=10)
    require(options["dbname"] == "budget_patterns", "Refusing to modify a database other than budget_patterns")
    options["password"] = os.getenv("PGPASSWORD") or getpass("PostgreSQL password: ")
    return psycopg.connect(**options, autocommit=True)


def initialize(conn):
    # All schema changes atomic. No DROP/TRUNCATE or CREATE DATABASE.
    with conn.transaction():
        for path in sorted((ROOT / "sql/stage").glob("0[1-4]_*.sql")):
            conn.execute(path.read_text(encoding="utf-8"))
    logging.info("STAGE DDL complete")


def load(conn, path, source):
    from psycopg import sql
    data, filename = read_input(path, source)
    digest = hashlib.sha256(data).hexdigest()
    _, fields, expected = SPECS[source]
    table = sql.Identifier("stage", source + "_raw")
    quality = sql.Identifier("stage", source + "_quality")
    # Per-source session lock: different sources may work in parallel; always release.
    lock = (29032026, 1 if source == "treasury" else 2)
    conn.execute("SELECT pg_advisory_lock(%s,%s)", lock)
    batch_id = None
    try:
        prior = conn.execute("""SELECT batch_id FROM stage.load_batch
            WHERE source_system=%s AND file_sha256=%s AND status='success'""", (source,digest)).fetchone()
        if prior:
            check = conn.execute(sql.SQL("SELECT row_count, passed FROM {} WHERE batch_id=%s").format(quality), (prior[0],)).fetchone()
            require(check == (expected, True), f"Previous successful batch {prior[0]} has invalid/missing rows")
            logging.info("%s: SKIPPED identical CSV; batch=%s sha256=%s",source,prior[0],digest)
            return prior[0], "skipped"
        # Autocommit persists the attempt before the data transaction.
        batch_id = conn.execute("""INSERT INTO stage.load_batch(source_system,source_file,file_sha256)
            VALUES (%s,%s,%s) RETURNING batch_id""",(source,filename,digest)).fetchone()[0]
        rows = parse_csv(data, source)
        validate(rows,source)
        columns = ["batch_id","csv_row_number"] + fields
        copy_command = sql.SQL("COPY {} ({}) FROM STDIN").format(table,sql.SQL(", ").join(map(sql.Identifier,columns)))
        with conn.transaction():
            with conn.cursor().copy(copy_command) as copy:
                for record_no,row in enumerate(rows,2):
                    copy.write_row([batch_id,record_no] + [row[f] if row[f] != "" else None for f in fields])
            actual = conn.execute(sql.SQL("SELECT row_count, passed FROM {} WHERE batch_id=%s").format(quality),(batch_id,)).fetchone()
            require(actual == (expected,True), f"SQL quality check failed: {actual}")
            conn.execute("""UPDATE stage.load_batch SET status='success', finished_at=clock_timestamp(),rows_loaded=%s
                WHERE batch_id=%s""",(expected,batch_id))
        logging.info("%s: SUCCESS batch=%s rows=%s sha256=%s",source,batch_id,expected,digest)
        return batch_id,"success"
    except Exception as exc:
        # COPY and its success update have rolled back; persist failure separately.
        # Do not overwrite committed success if connection was lost at COMMIT.
        if batch_id is not None:
            try:
                conn.execute("""UPDATE stage.load_batch SET status='failed',finished_at=clock_timestamp(),
                    rows_loaded=0,error_message=%s WHERE batch_id=%s AND status='running'""",(str(exc)[:2000],batch_id))
            except Exception:
                logging.error("Failed to update batch %s; inspect running batch after reconnect",batch_id)
        raise
    finally:
        if not conn.closed:
            conn.execute("SELECT pg_advisory_unlock(%s,%s)",lock)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--init",action="store_true",help="Apply STAGE DDL; can be combined with load")
    parser.add_argument("--check-only",action="store_true",help="Validate CSV without PostgreSQL connection")
    for source in SPECS:
        parser.add_argument("--"+source,type=Path,help="Existing input ZIP or extracted CSV")
    args = parser.parse_args()
    inputs = [(s,getattr(args,s)) for s in SPECS if getattr(args,s)]
    if not args.init and not inputs:
        parser.error("Provide --init and/or an input")
    if args.check_only and (args.init or not inputs):
        parser.error("--check-only requires inputs and cannot be combined with --init")
    logging.basicConfig(level=logging.INFO,format="%(asctime)s %(levelname)s %(message)s")
    failed = False
    if args.check_only:
        for source,path in inputs:
            try:
                data,name = read_input(path,source)
                profile = validate(parse_csv(data,source),source)
                print(json.dumps({**profile,"source_file":name,"sha256":hashlib.sha256(data).hexdigest()},ensure_ascii=False))
            except Exception as exc:
                logging.error("%s: %s",source,exc)
                failed = True
    else:
        with connection() as conn:
            if args.init:
                initialize(conn)
            for source,path in inputs:
                try:
                    load(conn,path,source)
                except Exception as exc:
                    logging.error("%s: %s",source,exc)
                    failed = True
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())
