"""Offline checks on already prepared CSV. No source parsing or DB writes."""
import argparse, csv, io, zipfile
from pathlib import Path
from decimal import Decimal
from collections import Counter, defaultdict

def read(path, member=None):
    if member:
        with zipfile.ZipFile(path) as z, z.open(member) as f:
            return list(csv.DictReader(io.TextIOWrapper(f, encoding="utf-8-sig")))
    with open(path, encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--treasury", required=True, help="treasury_expenses.csv")
    p.add_argument("--rosstat", required=True, help="rosstat_data_check_2021_2024.zip")
    p.add_argument("--audit", required=True, help="territory_audit_2021_2024.zip")
    args=p.parse_args()
    m=read(Path(__file__).resolve().parents[1]/"docs/evidence/ods_region_map.csv")
    original=read(args.audit,"territory_work/regions_85.csv")
    raw=read(args.treasury)
    ros=read(args.rosstat,"regional_panel_2021_2024.csv")
    audit=read(args.audit,"territory_work/treasury_mapping.csv")
    assert len(m)==85
    for field in ("region_id","region_name","treasury_source_code","rosstat_region"):
        assert len({x[field] for x in m})==85
    for k in original[0]:
        assert { (x["region_id"],x[k]) for x in original }=={ (x["region_id"],x[k]) for x in m }
    tm={x["treasury_source_code"]:x["region_id"] for x in m}
    rm={x["rosstat_region"]:x["region_id"] for x in m}
    assert set(tm)=={x["treasury_code"] for x in raw}
    assert set(rm)=={x["region"] for x in ros}
    years={"2021","2022","2023","2024"}
    sections={str(i).zfill(2)+"00" for i in range(1,15)}|{"TOTAL"}
    keys={(v,y,s) for v in tm.values() for y in years for s in sections}
    assert len(raw)==len(keys)==5100
    assert {(tm[x["treasury_code"]],x["year"],x["section_code"]) for x in raw}==keys
    assert {(rm[x["region"]],x["year"]) for x in ros}=={(v,y) for v in rm.values() for y in years}
    assert len(ros)==340
    assert {(x["region_id"],x["year"],x["source_code"]) for x in audit if x["region_id"]}=={(tm[x["treasury_code"]],x["year"],x["treasury_code"]) for x in raw}
    grouped=defaultdict(list)
    for x in raw:
        grouped[(x["treasury_code"],x["year"])].append(x)
    for rows in grouped.values():
        for field in ("executed_rub","approved_rub"):
            total=next(Decimal(x[field]) for x in rows if x["section_code"]=="TOTAL")
            assert total==sum(Decimal(x[field]) for x in rows if x["section_code"]!="TOTAL" and x[field]!="")
    print("PASS: 85 regions; 340 historical mappings; 5100 treasury and 340 rosstat keys; 680 totals")
    print("Treasury NULL:",{k:sum(not x[k] for x in raw) for k in ("executed_rub","approved_rub")})
    print("Rosstat NULL:",{k:sum(not x[k] for x in ros) for k in ros[0] if k not in ("year","region")})

if __name__=="__main__":
    main()
