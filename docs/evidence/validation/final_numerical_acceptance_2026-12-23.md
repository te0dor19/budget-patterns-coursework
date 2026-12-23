# Итоговая приемка PostgreSQL 18 — 23.12.2026 (PR #10)
Источник: девять фактических CSV текущего чата и архив validation_2021_2024.zip, без перепарсинга или нового fit. PostgreSQL 18 локально исполнен пользователем; повторная численная сверка проведена в рабочей среде по материализованным исходным CSV и архиву. Не подключались к пользовательской БД.

| Проверка | Строк | Результат |
|---|---:|---|
| directional agreement |572|PASS|
| signal rates |1120|PASS|
| persistence |280|PASS|
| common NC distances |10|PASS|
| cluster profiles |39|PASS|
| silhouette |170|PASS|
| sensitivity |200|PASS (20 итогов по 2 типам, primary по метрикам; 20 уникальных run)|
| primary decisions |95200|PASS exact states, tolerant relative deviations, structural counts/medians (47600)|
| structural refs |151690|PASS exact key/peer/rank, tolerant two distances|

Проверены уникальность ключей и NULL, rel_tol=1e-10, abs_tol=1e-9; 0 расхождений в проверенных полях. Исходный CSV содержит буквальное NULL для 42686 отсутствующих relative_delta_pct, эталон — пустое поле: штатный comparator сначала остановился на несовпадении формата NULL; исправлен только разбор missing в PR9, после чего PASS, отдельно NULL != 0. Никаких замен значений исходных файлов. max abs delta 5.820766091346741e-11 п.п., max native distance 8.881784197001252e-16, max common distance 4.440892098500626e-16. 20 сценариев агрегировано, не вся панель 952000 построчно. Временные эталоны/count не заявлены построчно проверенными данным тестом. Итоговая техническая приемка по запланированным тестам PASS; отдельный искусственный rollback и интеграционный SCD2 update test отложены.

## Повторный запуск (вывод)
```
PASS agreement 572
PASS rates 1120
PASS persistence 280
PASS common NC distances 10
PASS profiles 39
PASS silhouette 170
PASS sensitivity: 20 scenario totals, 2 primary scenario metric groups
PASS all seven exports (aggregate analytical equivalence; not row-level signal/peer equivalence).
PASS 95200 signal states and relative deviations; structural counts and medians
PASS 151690 reference IDs, ranks, distances
PASS strict NULL marker normalization; missing never equals numeric zero
```

## Исходные файлы (SHA256) — в чате/Library, не дублируются в Git
```
3fe44b959301a9d579a7ffc11511e95540c98e90bbab7767ccf8a0f6117d7154  data-1798033410451.csv
6f1a57294b64bcb634a047cd4d0f539a86c664e3c9ef0d98cf96b9872bef00c2  data-1798033535370.csv
8f83c8c6c74269aef7c34aec82313b43972fb3df184eaac73e2098aeb554bcd1  data-1798033721040.csv
562db75225bed7517114b92cd563684eb31a21fd57c2668789fc108ea38e7663  data-1798033750304.csv
129fab2d138c4fcfecacac7b078c474d0fcb2791c4932f92f6a629da4a44391c  data-1798033773443.csv
78ad59bf2a5eed08b60f6cd782ae6d9c36aa284f5fe766d258914d46c38d2355  data-1798033804810.csv
66c8ffbbb2890e7a55cec5335117a736800047a4885fcdf3e9ab27def06348a4  data-1798033866652.csv
95d2a8174ca3d18d09fddbefe96718708f765603d814d1c33f96ef7e07498031  data-1798034131586.csv
6a31c9211c35b7c1dc211932c7696622bc561e915c93d10de4c9c50a00bf9ea8  data-1798034435932.csv
d41019de1d21196b2a99c0232101cec9dfc0cc81474d79762134a3a84c62ab5c  validation_2021_2024.zip
```
По порядку имен data-1798033410451, 3535370, 3721040, 3750304, 3773443, 3804810, 3866652: семь аналитических CSV; 4131586 — primary_references.csv; 4435932 — primary_signals.csv. Из ZIP распакованы docs/evidence/validation CSV/gzip; feature_mapping.csv построен из features двух JSON моделей NC/NCF (feature_no, source_field, transform) в docs/evidence/approved. tests/compare_local_exports.py exports expected; для primary тест PR9 tests/compare_primary_exports.py, эталоны primary_joined.csv.gz и actual_reference_members.csv.gz поместить в docs/evidence/expected. Их SHA256 соответственно 4f5ee6a04a833e7b278c31c61b7ac733bcb50f22aea7943f50298a934b1e25c9 и fbc62941d1ce14418c5afec174a0cf377866ae4c013f15145835a8fa8ee73706.

## Фактические результаты
NC structural 7625 (4106 above/3519 below), NCF 7536 (3973/3563); temporal 4512 оба (3289/1223). Совместно оцениваемы 14223 structural, 6645 same / 241 opposite / 739 NC only / 650 NCF only / 5948 no_signal; Jaccard 0.803021148. Это исследовательский сигнал, не вывод о нарушениях или эффективности. 7 отдельных скриптов COMMIT: этап/полный s: 01 .696/.741; 02 .369/.437; 03 1.203/1.248; 04 .709/.756; 05 .004/.033; 06 .129/.166; 07 2.591/2.926; сумма 5.701/6.307 s (не единый benchmark). Единственный полный прогон 6.932 s, ≥34.6× относительно нижней границы старого незавершенного ожидания 240 s. План PostgreSQL и exact speedup не подтверждены.
Не выполнять merge без отдельного согласия.
