"""Run locally against accepted DB; never write to DWH."""
import csv
import json
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from db import snapshot
from contract import METRICS
import queries as q

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "acceptance_artifacts" / datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
OUT.mkdir(parents=True)
results = []
timings = []


def test(name, fn):
    start = time.perf_counter()
    try:
        fn()
        status, detail = "PASS", ""
    except Exception as exc:
        status, detail = "FAIL", type(exc).__name__
    elapsed = round(time.perf_counter() - start, 3)
    results.append(dict(test=name, status=status, seconds=elapsed, detail=detail))
    print(status, name, elapsed, flush=True)


def require(condition):
    if not condition:
        raise AssertionError("Contract mismatch")


def command(*args):
    # Do not persist raw driver diagnostics or environment variables.
    p = subprocess.run([sys.executable, *args], cwd=ROOT, capture_output=True, text=True, errors="replace", timeout=300)
    safe = [line for line in p.stdout.splitlines() if line.startswith("PASS ")]
    with (OUT / "test_output.log").open("a", encoding="utf-8") as log:
        log.write(str(args) + " exit=" + str(p.returncode) + "\n" + "\n".join(safe) + "\n")
    require(p.returncode == 0)


def live():
    with snapshot() as db:
        runs = db.runs()
        for code, run in runs.items():
            aid = run["analysis_run_id"]
            def profiles():
                require(bool(db.read(q.PROFILES, run["model_id"])))
            test(code + " profiles", profiles)
            for metric in METRICS:
                def heat():
                    rows = db.read(q.HEATMAP, aid, 2024, metric)
                    require(len(rows) == len({(r["region_id"],r["section_code"]) for r in rows}) == 1190)
                test(code + " heatmap " + metric, heat)
                def temporal():
                    section = db.read(q.SECTIONS, run["run_id"], 2024, "R001")[0]["section_code"]
                    rows = db.read(q.TEMPORAL, aid, "R001", section, metric)
                    require(len(rows)==4 and {r["year"] for r in rows}=={2021,2022,2023,2024})
                    require(next(r for r in rows if r["year"]==2021)["decision"]=="not_evaluable")
                test(code + " temporal " + metric, temporal)
        for metric in METRICS:
            for kind in ("structural","temporal"):
                def compare():
                    rows = db.read(q.COMPARE, runs["NC"]["analysis_run_id"], runs["NCF"]["analysis_run_id"], metric, kind)
                    require(len(rows)==len({(r["region_id"],r["year"],r["section_code"]) for r in rows})==4760)
                    require(all(r[d] is not None and r[d]!=0 for r in rows for m,d in (("nc_decision","nc_delta"),("ncf_decision","ncf_delta")) if r[m]=="signal"))
                test("comparison "+metric+" "+kind, compare)
                def sensitivity():
                    rows = db.read(q.SENSITIVITY, runs["NC"]["analysis_run_id"], metric, kind)
                    require(len(rows)==len({r["analysis_run_id"] for r in rows})==20)
                    require(all(0<=r["above"]+r["below"]<=r["evaluable"]<=4760 for r in rows))
                test("sensitivity "+metric+" "+kind, sensitivity)
        for i in range(10):
            start=time.perf_counter()
            rows=db.read(q.SIGNALS,runs["NC"]["analysis_run_id"],2021+i%4,"R001","nominal")
            require(len(rows)==14)
            timings.append({"sample":i+1,"seconds":round(time.perf_counter()-start,4)})


def ui():
    from streamlit.testing.v1 import AppTest
    from app import PAGES
    at=AppTest.from_file(str(ROOT/"app.py"), default_timeout=60).run()
    require(not at.exception and not at.error)
    for page in PAGES:
        at.sidebar.radio[0].set_value(page).run()
        require(not at.exception and not at.error)


def main():
    test("syntax", lambda: command("-m","compileall","-q","app.py","queries.py","contract.py","db.py","acceptance.py"))
    test("unit tests", lambda: command("-m","unittest","discover","-s","tests","-v"))
    test("existing SQL and permissions", lambda: command("check_local.py"))
    test("extended live checks", live)
    test("Streamlit five-page smoke test", ui)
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
