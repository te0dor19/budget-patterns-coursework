"""Offline checks of existing CSVs and DDS DDL; does not execute SQL or parse sources."""
import csv, io, re, sys, zipfile
from collections import Counter, defaultdict
from decimal import Decimal
from pathlib import Path
assert len(sys.argv)==4, 'usage: test_dds_contract.py treasury_expenses.csv regional_panel_2021_2024.csv|zip regions_85.csv'
def rows(p):
    p=Path(p)
    if p.suffix=='.zip':
        with zipfile.ZipFile(p) as z:
            return list(csv.DictReader(io.StringIO(z.read('regional_panel_2021_2024.csv').decode('utf-8-sig'))))
    with p.open(encoding='utf-8-sig',newline='') as f: return list(csv.DictReader(f))
b,i,m=map(rows,sys.argv[1:])
ddl=(Path(__file__).resolve().parents[1]/'sql/dds/01_install_dds.sql').read_text()
pipe=(Path(__file__).resolve().parents[1]/'sql/dds/02_install_pipeline.sql').read_text()
assert len(re.findall(r'CREATE TABLE IF NOT EXISTS dds\.',ddl))==17
assert len(m)==85 and len({r['region_id'] for r in m})==85 and len({r['federal_district'] for r in m})==8
assert {r['region_id'] for r in m if r['territory_scope']=='excludes_autonomous_okrugs'}=={'R022','R063'}
map_b={r['treasury_source_code'].zfill(2):r['region_id'] for r in m}
map_i={r['source_label']:r['region_id'] for r in m}
# Exact aliases in ODS are recorded in seed; source_label may differ from actual Rosstat CSV.
# ODS map was previously validated; assert unique panel names and keys here independently.
years={'2021','2022','2023','2024'}; sections={'TOTAL'}|{f'{k:02}00' for k in range(1,15)}
assert len(b)==5100 and len({(map_b[r['treasury_code']],r['year'],r['section_code']) for r in b})==5100
assert {r['year'] for r in b}==years and {r['section_code'] for r in b}==sections
assert all(r['source_report_date']==f"{int(r['year'])+1}-01-01" for r in b)
assert sum(not r['executed_rub'] for r in b)==320 and sum(not r['approved_rub'] for r in b)==96
groups=defaultdict(list)
for r in b: groups[(r['treasury_code'],r['year'])].append(r)
for group in groups.values():
    assert len(group)==15
    for field in ('executed_rub','approved_rub'):
        assert sum(Decimal(r[field]) for r in group if r['section_code']!='TOTAL' and r[field])==Decimal(next(r[field] for r in group if r['section_code']=='TOTAL'))
assert len(groups)==340
assert len(i)==340 and len({(r['region'],r['year']) for r in i})==340 and len({r['region'] for r in i})==85 and {r['year'] for r in i}==years
fields=list(i[0].keys())[2:]; assert len(fields)==14
missing={f:sum(not r[f] for r in i) for f in fields}
assert sum(missing.values())==1700
assert all(missing[f]==85 for f in fields[:5])
assert missing['density_land_2021_person_km2']==255
assert all(missing[f]==340 for f in fields[-3:])
assert all(("h."+f) in pipe and ("'"+f+"'") in ddl for f in fields)
values=[None if not r[f] else Decimal(r[f])*(1000 if f in fields[:2] else 1) for r in i for f in fields]
assert len(values)==4760 and values.count(None)==1700
print('PASS: 17 DDL tables; 85 regions/8 districts; 5100 budget rows, report dates, 680 totals, NULL 320/96; 340 Rosstat rows, 4760 indicator facts, 1700 NULL; 14 indicator mappings; 2 territory exclusions.')
print('NOT EXECUTED: PostgreSQL DDL, transactions, 22 DQ checks, idempotency, actual scope guard and model triggers.')
