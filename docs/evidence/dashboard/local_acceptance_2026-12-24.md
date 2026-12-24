# Повторная локальная автоматическая приёмка BI — 24.12.2026

Источник: предоставленный пользователем архив `20261224T033251455180Z.zip`, SHA-256 `a9e37dc06a4a8b8ff01fe2a673113215c4413085b848b1aac57a21bebe33d22a`. Проверена версия a24ecbb325dba353898f2775bbf8f418a5312c64, tracked changes false. PostgreSQL 18 — локальная установка пользователя; повторного запуска на стороне ассистента не было.

**Результат: 64/64 строки автоматического отчёта PASS (включая агрегирующие записи, не 64 независимых теста); 12 unittest PASS; 5/5 страниц AppTest PASS.** Сверка принятого направленного совпадения structural и temporal PASS. Первый прогон 8951e7a был FAIL из-за таймаута 10.007 с и каскада ошибок транзакции; повторный nominal structural comparison 0.157 с (точное ускорение неизвестно, ранее запрос был прерван). Все 10 вариантов comparison 0.157–0.197 с, 10 вариантов sensitivity 0.982–1.303 с. 10 замеров SQL: среднее 11.28 мс, медиана 10.85 мс, p95 (линейная интерполяция) 14.98 мс, максимум 15.7 мс. Это не browser latency.

Остаются визуальная проверка и интерактивность, полный аудит прав/членства/PUBLIC и замеры браузера, проверка покрытия исходного дизайна (в частности карта и другие отложенные визуализации). Не считать этот протокол полной пользовательской приёмкой или подтверждением всех исходных требований.

## Оригинальный автоматический отчёт

# Dashboard acceptance
Commit: a24ecbb325dba353898f2775bbf8f418a5312c64
Tracked changes: False
Automatic result: PASS

| Test | Result | Seconds | Detail |
|---|---|---:|---|
| syntax | PASS | 0.045 |  |
| unit tests | PASS | 0.085 |  |
| existing SQL and permissions | PASS | 0.924 |  |
| NC profiles | PASS | 0.081 |  |
| NC heatmap nominal | PASS | 0.076 |  |
| NC temporal nominal | PASS | 0.017 |  |
| NC heatmap share | PASS | 0.082 |  |
| NC temporal share | PASS | 0.018 |  |
| NC heatmap per_capita | PASS | 0.078 |  |
| NC temporal per_capita | PASS | 0.016 |  |
| NC heatmap plan_execution | PASS | 0.078 |  |
| NC temporal plan_execution | PASS | 0.015 |  |
| NC heatmap real | PASS | 0.083 |  |
| NC temporal real | PASS | 0.019 |  |
| NCF profiles | PASS | 0.048 |  |
| NCF heatmap nominal | PASS | 0.067 |  |
| NCF temporal nominal | PASS | 0.015 |  |
| NCF heatmap share | PASS | 0.078 |  |
| NCF temporal share | PASS | 0.012 |  |
| NCF heatmap per_capita | PASS | 0.06 |  |
| NCF temporal per_capita | PASS | 0.011 |  |
| NCF heatmap plan_execution | PASS | 0.068 |  |
| NCF temporal plan_execution | PASS | 0.009 |  |
| NCF heatmap real | PASS | 0.064 |  |
| NCF temporal real | PASS | 0.013 |  |
| comparison nominal structural | PASS | 0.157 |  |
| sensitivity nominal structural | PASS | 0.982 |  |
| comparison nominal temporal | PASS | 0.184 |  |
| sensitivity nominal temporal | PASS | 1.178 |  |
| comparison share structural | PASS | 0.178 |  |
| sensitivity share structural | PASS | 1.276 |  |
| comparison share temporal | PASS | 0.197 |  |
| sensitivity share temporal | PASS | 1.233 |  |
| comparison per_capita structural | PASS | 0.168 |  |
| sensitivity per_capita structural | PASS | 1.285 |  |
| comparison per_capita temporal | PASS | 0.185 |  |
| sensitivity per_capita temporal | PASS | 1.303 |  |
| comparison plan_execution structural | PASS | 0.179 |  |
| sensitivity plan_execution structural | PASS | 1.173 |  |
| comparison plan_execution temporal | PASS | 0.192 |  |
| sensitivity plan_execution temporal | PASS | 1.206 |  |
| comparison real structural | PASS | 0.169 |  |
| sensitivity real structural | PASS | 1.105 |  |
| comparison real temporal | PASS | 0.164 |  |
| sensitivity real temporal | PASS | 1.189 |  |
| accepted directional counts structural | PASS | 0.0 |  |
| accepted directional counts temporal | PASS | 0.0 |  |
| SQL timing 1 | PASS | 0.016 |  |
| SQL timing 2 | PASS | 0.01 |  |
| SQL timing 3 | PASS | 0.011 |  |
| SQL timing 4 | PASS | 0.01 |  |
| SQL timing 5 | PASS | 0.01 |  |
| SQL timing 6 | PASS | 0.015 |  |
| SQL timing 7 | PASS | 0.012 |  |
| SQL timing 8 | PASS | 0.013 |  |
| SQL timing 9 | PASS | 0.013 |  |
| SQL timing 10 | PASS | 0.009 |  |
| extended live execution | PASS | 15.031 |  |
| Streamlit page: Обзор расходов | PASS | 1.583 |  |
| Streamlit page: Кластеры и аналоги | PASS | 0.654 |  |
| Streamlit page: Структурные паттерны | PASS | 0.629 |  |
| Streamlit page: Временные паттерны | PASS | 0.511 |  |
| Streamlit page: Устойчивость | PASS | 2.234 |  |
| Streamlit smoke execution | PASS | 6.931 |  |

Manual checks pending:
- Visual layout and chart interaction
- Full security audit
- End-to-end browser latency

## Журнал тестов

```text
('-m', 'compileall', '-q', 'app.py', 'queries.py', 'contract.py', 'db.py', 'acceptance.py') exit=0

('-m', 'unittest', 'discover', '-s', 'tests', '-v') exit=0
test_accepts_primary (test_contract.ContractTests.test_accepts_primary) ... ok
test_actual_peers (test_contract.ContractTests.test_actual_peers) ... ok
test_directional_agreement_joint_domain (test_contract.ContractTests.test_directional_agreement_joint_domain) ... ok
test_lineage_keys (test_contract.ContractTests.test_lineage_keys) ... ok
test_missing_run (test_contract.ContractTests.test_missing_run) ... ok
test_no_signal_not_zero_or_missing (test_contract.ContractTests.test_no_signal_not_zero_or_missing) ... ok
test_queries_read_only_allowlist (test_contract.ContractTests.test_queries_read_only_allowlist) ... ok
test_reject_wrong_peer (test_contract.ContractTests.test_reject_wrong_peer) ... ok
test_rejects_sensitivity (test_contract.ContractTests.test_rejects_sensitivity) ... ok
test_rejects_wrong_pair (test_contract.ContractTests.test_rejects_wrong_pair) ... ok
test_total_and_signal_grain (test_contract.ContractTests.test_total_and_signal_grain) ... ok
test_totals_coverage (test_contract.ContractTests.test_totals_coverage) ... ok
Ran 12 tests in 0.001s
OK
('check_local.py',) exit=0
PASS NC structural counts
PASS TOTAL 85 x 4
PASS TOTAL coverage 2021
PASS TOTAL coverage 2022
PASS TOTAL coverage 2023
PASS TOTAL coverage 2024
PASS region count
PASS 14 sections: R068
PASS share signal found
PASS five actual peers
PASS unique lineage 2803
PASS unique lineage 2816
PASS unique lineage 2561
PASS unique lineage 2574
PASS unique lineage 3655
PASS unique lineage 3668
PASS unique lineage 2743
PASS unique lineage 2756
PASS unique lineage 3190
PASS unique lineage 3203
PASS unique lineage 3385
PASS unique lineage 3398
PASS scope guard R033
PASS real NULL
PASS NCF structural counts
PASS TOTAL 85 x 4
PASS TOTAL coverage 2021
PASS TOTAL coverage 2022
PASS TOTAL coverage 2023
PASS TOTAL coverage 2024
PASS region count
PASS 14 sections: R068
PASS share signal found
PASS five actual peers
PASS unique lineage 2803
PASS unique lineage 2816
PASS unique lineage 2561
PASS unique lineage 2574
PASS unique lineage 3655
PASS unique lineage 3668
PASS unique lineage 2863
PASS unique lineage 2876
PASS unique lineage 2743
PASS unique lineage 2756
PASS unique lineage 3190
PASS unique lineage 3203
PASS scope guard R033
PASS real NULL
PASS dedicated non-admin role
PASS no effective write privileges on DWH relations
PASS no CREATE on DWH schemas
PASS read-only transaction
PASS local vertical slice SQL checks (UI and permissions audit separate)
```

## Замеры SQL

```csv
sample,seconds
1,0.0157
2,0.0091
3,0.0101
4,0.0093
5,0.0095
6,0.0141
7,0.0116
8,0.0126
9,0.0123
10,0.0085
```
