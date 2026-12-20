"""Extract annual consolidated regional budget execution, excluding TGVF."""
import argparse
import ast
import csv
import hashlib
import io
import json
import re
import zipfile
from collections import Counter
from decimal import Decimal
from pathlib import Path

import xlrd

YEARS = range(2021, 2025)
CODES = {f'{i:02}' for i in range(1, 70)} | {f'{i:02}' for i in range(71, 81)} | {'84','87','88','90','91','94'}
SECTIONS = {f'{i:02}00' for i in range(1, 15)}
KEYS = SECTIONS | {'TOTAL'}
SCOPE = 'консолидированный бюджет субъекта Российской Федерации'
CENT = Decimal('0.01')

def check(condition, message):
    if not condition:
        raise ValueError(message)

def amount(value):
    if isinstance(value, (int, float)):
        return Decimal(str(value)).quantize(CENT)
    check(value == '', f'Unexpected nonnumeric amount: {value!r}')
    return None

def section(row, offset):
    if str(row[offset]).strip().lower().startswith('расходы бюджета - всего'):
        return 'TOTAL'
    if row[offset+2]=='000' and row[offset+4]=='0000000000' and row[offset+5]=='000':
        code = str(row[offset+3])
        if re.fullmatch(r'\d{2}00', code):
            check(code in SECTIONS, f'Unexpected section {code}')
            return code
    return None

def extract_report(data, filename, year, archive, inner):
    book = xlrd.open_workbook(file_contents=data, on_demand=True)
    try:
        old = year == 2021
        h = book.sheet_by_name('стр.1_2' if old else '0503317_Д')
        s = book.sheet_by_name('стр.3_4' if old else '0503317_Р')
        hc = 16 if old else 17
        date = f'01.01.{year+1}'
        check(h.cell_value(3,hc)=='0503317', f'{filename}: form')
        check(h.cell_value(4,hc)==date and date in filename, f'{filename}: date mismatch')
        check('Годовая' in h.cell_value(7,0), f'{filename}: not annual')
        check(str(h.cell_value(8,hc))=='383' and 'руб.' in h.cell_value(8,0), f'{filename}: unit')
        top = 3 if old else 1
        off = 19 if old else 20
        c = off+8
        check(s.cell_value(top,6).strip()=='Утвержденные бюджетные назначения', f'{filename}: plan header')
        check(s.cell_value(top,c-2).strip()=='Исполнено', f'{filename}: execution header')
        check(s.cell_value(top+1,8).strip()==SCOPE and s.cell_value(top+1,c).strip()==SCOPE, f'{filename}: scope')
        sha = hashlib.sha256(data).hexdigest()
        rows = {}
        for idx in range(s.nrows):
            row = s.row_values(idx)
            key = section(row,off)
            if key is None:
                continue
            check(key not in rows, f'{filename}: duplicate {key}')
            check(section(row,0)==key, f'{filename}: plan/execution key mismatch at {idx+1}')
            for col in (8,c):
                check(s.cell_type(idx,col) in (xlrd.XL_CELL_EMPTY,xlrd.XL_CELL_BLANK,xlrd.XL_CELL_NUMBER),f'{filename}: invalid cell type')
            actual = amount(row[c])
            plan = amount(row[8])
            rows[key] = dict(year=year, treasury_code=filename[:2], section_code=key,
                section_label=str(row[off]).strip(), executed_rub=actual, approved_rub=plan,
                execution_status='blank' if actual is None else 'reported',
                plan_status='blank' if plan is None else 'reported',
                source_report_date=f'{year+1}-01-01', source_archive=archive,
                source_inner_archive=inner, source_file=filename, source_sheet=s.name, source_row=idx+1,
                execution_column=c+1, plan_column=9, source_sha256=sha,
                source_region_label=str(h.cell_value(6,3)).strip(),
                source_financial_authority=str(h.cell_value(5,3)).strip(),
                source_oktmo=str(h.cell_value(6,hc)).strip())
        check('TOTAL' in rows, f'{filename}: missing total')
        missing = KEYS-set(rows)
        for key in sorted(missing):
            rows[key] = dict(rows['TOTAL'],section_code=key,section_label='',executed_rub=None,approved_rub=None,
                execution_status='absent_row',plan_status='absent_row',source_row=None)
        total=rows['TOTAL']['executed_rub']
        check(total is not None and total>0, f'{filename}: invalid total')
        delta=sum(r['executed_rub'] for k,r in rows.items() if k!='TOTAL' and r['executed_rub'] is not None)-total
        check(abs(delta)<=CENT, f'{filename}: execution reconciliation {delta}')
        plan_total=rows['TOTAL']['approved_rub']
        plan_delta=(sum(r['approved_rub'] for k,r in rows.items() if k!='TOTAL' and r['approved_rub'] is not None)-plan_total) if plan_total is not None else None
        check(plan_delta is not None and abs(plan_delta)<=CENT, f'{filename}: plan reconciliation {plan_delta}')
        dq=dict(year=year,treasury_code=filename[:2],source_file=filename,report_date=f'{year+1}-01-01',
                sections=14-len(missing),absent_sections=';'.join(sorted(missing)),execution_blank=';'.join(k for k in sorted(SECTIONS) if rows[k]['execution_status']=='blank'),
                plan_blank=';'.join(k for k in sorted(SECTIONS) if rows[k]['plan_status']=='blank'),
                execution_diff_rub=delta,plan_diff_rub=plan_delta,status='PASS')
        return list(rows.values()),dq
    finally:
        book.release_resources()

def annual_bytes(source, year):
    name=f'treasury_{year}_01_01.zip'
    if source.is_dir():
        return (source/name).read_bytes(),name
    with zipfile.ZipFile(source) as z:
        matches=[n for n in z.namelist() if n.rsplit('/',1)[-1]==name]
        check(len(matches)==1,f'{name}: missing or ambiguous')
        return z.read(matches[0]),name

def extract(source):
    rows=[]; reports=[]; excluded=[]
    for year in YEARS:
        data,archive=annual_bytes(source,year)
        with zipfile.ZipFile(io.BytesIO(data)) as a:
            matches=[n for n in a.namelist() if '0503317' in n and 'html' not in n.lower() and n.lower().endswith('.zip')]
            check(len(matches)==1,f'{archive}: ambiguous form archive')
            inner=matches[0]
            with zipfile.ZipFile(io.BytesIO(a.read(inner))) as b:
                seen=set()
                for n in b.namelist():
                    match=re.fullmatch(r'(\d{2})_\d{2}\.\d{2}\.\d{4}_0503317\.xls',n,re.I)
                    if not match or match[1] not in CODES:
                        excluded.append(dict(year=year,source_file=n,reason='outside fixed panel or aggregate/non-XLS'))
                        continue
                    code=match[1]
                    check(code not in seen,f'{year}: duplicate {code}')
                    seen.add(code)
                    r,d=extract_report(b.read(n),n,year,archive,inner)
                    rows.extend(r); reports.append(d)
                check(seen==CODES,f'{year}: missing {CODES-seen}')
        print(f'{year}: {len(seen)} reports',flush=True)
    rows.sort(key=lambda r:(r['year'],r['treasury_code'],r['section_code']))
    reports.sort(key=lambda r:(r['year'],r['treasury_code']))
    check(len(rows)==5100 and len({(r['year'],r['treasury_code'],r['section_code']) for r in rows})==5100,'panel size/uniqueness')
    return rows,reports,excluded

def compare_audit(rows,path):
    index={(str(r['year']),r['treasury_code'],r['section_code']):r for r in rows}
    checked=set()
    with open(path,encoding='utf-8-sig',newline='') as f:
        for r in csv.DictReader(f):
            if r['in_panel']!='True': continue
            for key,field in [('TOTAL','total'),('0700','education'),('0800','culture')]:
                k=(r['year'],r['code'],key)
                expected=Decimal(r[field]) if key=='TOTAL' else Decimal(str(ast.literal_eval(r[field])[0]))
                check(index[k]['executed_rub']==expected.quantize(CENT),f'audit mismatch {k}')
                checked.add(k)
    check(len(checked)==1020,'audit coverage')
    return len(checked)

def write_csv(path, rows):
    with path.open('w',encoding='utf-8',newline='') as f:
        writer=csv.DictWriter(f,fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('source',type=Path,help='data_coursework.zip or directory with annual ZIPs')
    p.add_argument('--out',type=Path,default=Path('output'))
    p.add_argument('--audit',type=Path,help='previous treasury_audit.csv for cross-check')
    args=p.parse_args()
    rows,reports,excluded=extract(args.source)
    compared=compare_audit(rows,args.audit) if args.audit else None
    summary=dict(status='PASS',reports=len(reports),rows=len(rows),regions=len(CODES),years=list(YEARS),
        sections=14,duplicate_keys=0,execution_blank_by_section=dict(Counter(r['section_code'] for r in rows if r['execution_status']=='blank')),
        absent_rows_by_section=dict(Counter(r['section_code'] for r in rows if r['execution_status']=='absent_row')),
        plan_blank_by_section=dict(Counter(r['section_code'] for r in rows if r['plan_status']=='blank')),
        max_execution_diff_rub=str(max(abs(r['execution_diff_rub']) for r in reports)),
        max_plan_diff_rub=str(max(abs(r['plan_diff_rub']) for r in reports)),audit_values_matched=compared,
        xlrd_version=xlrd.__version__)
    args.out.mkdir(parents=True,exist_ok=True)
    write_csv(args.out/'treasury_expenses.csv',rows)
    write_csv(args.out/'treasury_quality.csv',reports)
    write_csv(args.out/'treasury_excluded.csv',excluded)
    (args.out/'treasury_quality_summary.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    print(json.dumps(summary,ensure_ascii=False,indent=2))

if __name__=='__main__':
    main()
