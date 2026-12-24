"""Run against the already accepted PostgreSQL database, not a synthetic fixture."""
from db import snapshot
from contract import validate_peers, lineage_keys, summarize_totals
import queries as q


def check(condition, message):
    if not condition:
        raise RuntimeError(message)
    print("PASS", message)


def main():
    with snapshot() as db:
        runs = db.runs()
        for code, expected in (("NC", 7625), ("NCF", 7536)):
            run = runs[code]
            aid = run["analysis_run_id"]
            rows = db.read(q.COUNTS, aid)
            check(len(rows) == 1 and rows[0]["observations"] == 23800
                  and rows[0]["signals"] == expected, code + " structural counts")
            totals = db.read(q.TOTALS, run["run_id"])
            check(len(totals) == 340, "TOTAL 85 x 4")
            for year in range(2021, 2025):
                check(summarize_totals([r for r in totals if r["year"] == year])[2] == 85,
                      f"TOTAL coverage {year}")
            regions = db.read(q.REGIONS)
            check(len(regions) == 85, "region count")
            found = None
            for region in regions:
                rows = db.read(q.SIGNALS, aid, 2023, region["region_id"], "share")
                check(len(rows) == 14, "14 sections: " + region["region_id"])
                found = next((s for s in rows if s["decision"] == "signal"), None)
                if found:
                    break
            check(found is not None, "share signal found")
            peers = db.read(q.PEERS, found["observation_id"], aid)
            validate_peers(found, peers)
            check(len(peers) == 5, "five actual peers")
            for observation in [found, *peers]:
                for _, section, version in lineage_keys(observation):
                    key = (observation["run_id"], observation["region_id"], observation["year"])
                    records = (db.read(q.BUDGET_LINEAGE, *key, section, version) if section else
                               db.read(q.POPULATION_LINEAGE, *key, version))
                    check(len(records) == 1, "unique lineage " + str(version))
            blocked = db.read(q.SIGNALS, aid, 2024, "R033", "share")
            check(len(blocked) == 14 and all(r["decision"] == "not_evaluable" for r in blocked), "scope guard R033")
            real = db.read(q.SIGNALS, aid, 2024, "R001", "real")
            check(len(real) == 14 and all(r["metric_status"] == "method_unapproved" and r["metric_value"] is None for r in real), "real NULL")
        with db.conn.cursor() as cur:
            cur.execute("SELECT current_user AS login, rolsuper, rolcreaterole, rolcreatedb, rolbypassrls FROM pg_roles WHERE rolname=current_user")
            role = cur.fetchone()
            check(role["login"] == "budget_dashboard" and not any(role[k] for k in
                  ("rolsuper", "rolcreaterole", "rolcreatedb", "rolbypassrls")), "dedicated non-admin role")
            cur.execute("""
                SELECT count(*) AS n FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
                WHERE n.nspname IN ('stage','ods','dds','dmt') AND c.relkind IN ('r','p','v','m','f')
                AND (has_table_privilege(c.oid,'INSERT') OR has_table_privilege(c.oid,'UPDATE')
                   OR has_table_privilege(c.oid,'DELETE') OR has_table_privilege(c.oid,'TRUNCATE'))
            """)
            check(cur.fetchone()["n"] == 0, "no effective write privileges on DWH relations")
            cur.execute("SELECT count(*) AS n FROM pg_namespace WHERE nspname IN ('stage','ods','dds','dmt') AND has_schema_privilege(oid,'CREATE')")
            check(cur.fetchone()["n"] == 0, "no CREATE on DWH schemas")
            cur.execute("SHOW transaction_read_only")
            check(cur.fetchone()["transaction_read_only"] == "on", "read-only transaction")
    print("PASS local vertical slice SQL checks (UI and permissions audit separate)")


if __name__ == "__main__":
    main()
