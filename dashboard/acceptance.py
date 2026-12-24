"""Run locally against accepted DB; never write to DWH."""
import csv
import json
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from db import snapshot
from contract import METRICS, directional_agreement
import queries as q

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "acceptance_artifacts" / datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
OUT.mkdir(parents=True)
results = []
timings = []


def test(name, fn, db=None):
    start = time.perf_counter()
    try:
        if db is None:
            fn()
        else:
            # Nested transaction = savepoint. A canceled query must not poison
            # the remaining tests in the same read-only snapshot.
            with db.conn.transaction():
                fn()
        status, detail = "PASS", ""
    except Exception as exc:
        status, detail = "FAIL", type(exc).__name__
    elapsed = round(time.perf_counter() - start, 3)
    results.append(dict(test=name, status=status, seconds=elapsed, detail=detail))
    print(status, name, elapsed, detail, flush=True)
    return status == "PASS"


def require(condition):
    if not condition:
        raise AssertionError("Contract mismatch")


def command(*args):
    # Do not persist raw driver diagnostics or environment variables.
    p = subprocess.run([sys.executable, *args], cwd=ROOT, capture_output=True, text=True, errors="replace", timeout=300)
    safe = [line for line in p.stdout.splitlines() if line.startswith("PASS ")]
    if "unittest" in args:
        safe += [line for line in p.stderr.splitlines()
                 if line.startswith(("test_", "Ran ", "OK", "FAILED ("))]
    with (OUT / "test_output.log").open("a", encoding="utf-8") as log:
        log.write(str(args) + " exit=" + str(p.returncode) + "\n" + "\n".join(safe) + "\n")
    require(p.returncode == 0)


def live():
    with snapshot() as db:
        runs = db.runs()
        aggregate = {kind: [] for kind in ("structural", "temporal")}
        for code, run in runs.items():
            aid = run["analysis_run_id"]
            def profiles():
                require(bool(db.read(q.PROFILES, run["model_id"])))
            test(code + " profiles", profiles, db)
            for metric in METRICS:
                def heat():
                    rows = db.read(q.HEATMAP, aid, 2024, metric)
                    require(len(rows) == len({(r["region_id"],r["section_code"]) for r in rows}) == 1190)
                test(code + " heatmap " + metric, heat, db)
                def temporal():
                    section = db.read(q.SECTIONS, run["run_id"], 2024, "R001")[0]["section_code"]
                    rows = db.read(q.TEMPORAL, aid, "R001", section, metric)
                    require(len(rows)==4 and {r["year"] for r in rows}=={2021,2022,2023,2024})
                    require(next(r for r in rows if r["year"]==2021)["decision"]=="not_evaluable")
                test(code + " temporal " + metric, temporal, db)
        for metric in METRICS:
            for kind in ("structural","temporal"):
                def compare():
                    rows = db.read(q.COMPARE, runs["NC"]["analysis_run_id"], runs["NCF"]["analysis_run_id"], metric, kind)
                    require(len(rows)==len({(r["region_id"],r["year"],r["section_code"]) for r in rows})==4760)
                    require(all(r[d] is not None and r[d]!=0 for r in rows for m,d in (("nc_decision","nc_delta"),("ncf_decision","ncf_delta")) if r[m]=="signal"))
                    aggregate[kind].append(directional_agreement(rows))
                test("comparison "+metric+" "+kind, compare, db)
                def sensitivity():
                    rows = db.read(q.SENSITIVITY, runs["NC"]["analysis_run_id"], metric, kind)
                    require(len(rows)==len({r["analysis_run_id"] for r in rows})==20)
                    require(all(0<=r["above"]+r["below"]<=r["evaluable"]<=4760 for r in rows))
                test("sensitivity "+metric+" "+kind, sensitivity, db)
        expected = {
            "structural": dict(joint=14223, same=6645, opposite=241, nc_only=739, ncf_only=650, neither=5948),
            "temporal": dict(joint=12034, same=4512, opposite=0, nc_only=0, ncf_only=0, neither=7522),
        }
        for kind, target in expected.items():
            def reference():
                require(len(aggregate[kind]) == len(METRICS))
                require(all(sum(r[key] for r in aggregate[kind]) == value for key, value in target.items()))
            test("accepted directional counts " + kind, reference, db)
        for i in range(10):
            def measure():
                start = time.perf_counter()
                rows = db.read(q.SIGNALS, runs["NC"]["analysis_run_id"], 2021+i%4, "R001", "nominal")
                require(len(rows)==14)
                timings.append({"sample":i+1,"seconds":round(time.perf_counter()-start,4)})
            test("SQL timing " + str(i+1), measure, db)


def ui():
    from streamlit.testing.v1 import AppTest
    from app import PAGES
    for page in PAGES:
        def smoke():
            at = AppTest.from_file(str(ROOT/"app.py"), default_timeout=60).run()
            require(not at.exception and not at.error)
            if page != PAGES[0]:
                at.sidebar.radio[0].set_value(page).run()
            require(not at.exception and not at.error)
            require(bool(at.get("plotly_chart")))
        test("Streamlit page: " + page, smoke)


def main():
    test("syntax", lambda: command("-m","compileall","-q","app.py","queries.py","contract.py","db.py","acceptance.py"))
    test("unit tests", lambda: command("-m","unittest","discover","-s","tests","-v"))
    test("existing SQL and permissions", lambda: command("check_local.py"))
    test("extended live execution", live)
    test("Streamlit smoke execution", ui)
    commit=subprocess.run(["git","rev-parse","HEAD"],cwd=ROOT,capture_output=True,text=True).stdout.strip()
    dirty=bool(subprocess.run(["git","status","--porcelain","--untracked-files=no"],cwd=ROOT,capture_output=True,text=True).stdout.strip())
    report={"commit":commit,"tracked_changes":dirty,"python":sys.version.split()[0],"results":results,"manual":["Visual layout and chart interaction","Full security audit","End-to-end browser latency"]}
    (OUT/"acceptance_results.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")
    with (OUT/"performance.csv").open("w",newline="",encoding="utf-8") as f:
        writer=csv.DictWriter(f,fieldnames=["sample","seconds"]);writer.writeheader();writer.writerows(timings)
    failed=any(r["status"]=="FAIL" for r in results)
    lines=["# Dashboard acceptance",f"Commit: {commit}",f"Tracked changes: {dirty}",f"Automatic result: {'FAIL' if failed else 'PASS'}","","| Test | Result | Seconds | Detail |","|---|---|---:|---|"]
    lines += [f"| {r['test']} | {r['status']} | {r['seconds']} | {r['detail']} |" for r in results]
    lines += ["","Manual checks pending:"]+["- "+x for x in report["manual"]]
    (OUT/"acceptance_report.md").write_text("\n".join(lines),encoding="utf-8")
    print(OUT)
    return int(failed)

if __name__=="__main__":
    sys.exit(main())

