"""Independent validation of exported CSVs (standard library only)."""
import csv
import sys
from collections import defaultdict, Counter
from decimal import Decimal
from pathlib import Path

def verify(path):
    with (path/'treasury_expenses.csv').open(encoding='utf-8',newline='') as f:
        rows=list(csv.DictReader(f))
    groups=defaultdict(dict)
    for r in rows:
        key=(r['year'],r['treasury_code'])
        assert r['section_code'] not in groups[key]
        groups[key][r['section_code']]=r
        assert r['source_report_date']==f"{int(r['year'])+1}-01-01"
        for col,status in [('executed_rub','execution_status'),('approved_rub','plan_status')]:
            assert (r[col]!='') == (r[status]=='reported')
        assert len(r['source_sha256'])==64
        assert (r['source_row']=='') == (r['execution_status']=='absent_row')
    assert len(rows)==5100 and len(groups)==340
    assert Counter(y for y,c in groups)=={str(y):85 for y in range(2021,2025)}
    assert len({c for y,c in groups})==85
    for g in groups.values():
        assert set(g)=={'TOTAL'}|{f'{i:02}00' for i in range(1,15)}
        for col in ('executed_rub','approved_rub'):
            assert sum(Decimal(r[col]) for k,r in g.items() if k!='TOTAL' and r[col])==Decimal(g['TOTAL'][col])
    print('PASS: 5100 keys, 340 groups, 14 sections + TOTAL, dates, status and both reconciliations')

if __name__=='__main__':
    verify(Path(sys.argv[1]))
