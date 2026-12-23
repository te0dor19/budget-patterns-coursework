# Финальная аналитическая сверка PostgreSQL 18 (PR #10)

**Текущее состояние:** полный read-only SQL уже успешно выполнен за 6.932 s (8/8 этапов, COMMIT). Повторная загрузка, кластеризация, DMT, DQ и performance-тест не нужны. Фактические значения сопоставлены с офлайн-эталонами, PASS. [Итоговый протокол](evidence/validation/final_numerical_acceptance_2026-12-23.md). Инструкция ниже оставлена для воспроизведения.

## A. Подготовка
1. Распаковать уже выданный архив validation_performance_hotfix_2021_2024.zip в отдельную папку. Внутри есть sql/validation/queries, tests/compare_local_exports.py и expected/ с неизмененными эталонами. Создать папку exports рядом с expected.
2. Подключить pgAdmin к budget_patterns; использовать Query Tool. Первичные DMT analysis_run_id=3 и 4, DDS model_id=1 и 2, k=5, q=.9, threshold=15. Не менять их и не открывать старые генераторы. Проверки READ ONLY.
3. Для каждого SQL из таблицы открыть отдельную вкладку, F5. В Data Output использовать Save results to file / Download as CSV (UTF-8, заголовки столбцов, разделитель запятая, NULL пустое поле или буквальный NULL). Не пересохранять CSV в Excel. Название точно как в таблице. Если после последнего DO/COMMIT grid скрывается: выделить от BEGIN до конца аналитического SELECT включительно, F5, сохранить Data Output; затем выделить только заключительный DO и COMMIT, F5. При ERROR отдельно ROLLBACK; не продолжать с недействительным экспортом.

| SQL в sql/validation/queries/ | CSV в exports/ | Ожидается строк (без заголовка) |
|---|---|---:|
| 01_directional_agreement.sql | 01_directional_agreement.csv | 572 |
| 02_signal_rates.sql | 02_signal_rates.csv | 1120 |
| 03_persistence.sql | 03_persistence.csv | 280 |
| 04_peer_distances.sql | 04_peer_distances.csv | 10 |
| 05_cluster_profiles.sql | 05_cluster_profiles.csv | 39 |
| 06_silhouette.sql | 06_silhouette.csv | 170 |
| 07_sensitivity.sql | 07_sensitivity.csv | 200 (20×10) |

Число строк — предварительный контроль, не замена сравнению значений. Для q7 20 уникальных analysis_run_id текущего code_commit/method/reference, по 10 строк каждый.

## B. Автоматизированная сверка семи агрегатов
Открыть PowerShell в корне распакованного архива:
```powershell
py -3 -m pip install pandas numpy
py -3 tests/compare_local_exports.py exports expected
```
Если Python окружение уже содержит pandas/numpy, установка не нужна. Сравниваются ключи, дискретные значения и числа (rel_tol=1e-10, abs_tol=1e-9); NULL не превращается в 0, дубли запрещены. Сверка sensitivity проверяет 20 итогов по модели/k/q/threshold/типу и обе первичные модели по метрикам. Ожидаемые сообщения: PASS agreement, PASS rates, PASS persistence, PASS common NC distances, PASS profiles, PASS silhouette, PASS sensitivity, PASS all seven exports. SQL агрегаты не доказывают построчное равенство всех 20 сценариев.
Прислать семь CSV (можно одним ZIP) и полный вывод терминала. При AssertionError сохранить ошибку и файлы; не исправлять значения вручную.

### Контрольные ориентиры primary
- Structural: jointly evaluable 14 223, same direction 6 645, opposite 241, NC-only 739, NCF-only 650, both no_signal 5 948; Jaccard ≈0.803021148.
- Temporal: jointly evaluable 12 034, same direction 4 512, opposite 0, both no_signal 7 522; Jaccard 1.
- Structural signals NC 7625, NCF 7536, temporal 4512 у каждой. Офлайн-эталоны подтверждены локальным численным сравнением.

## C. Построчное совпадение primary (в дополнение к агрегатам)
Распаковать ранее выданный dmt_performance_hotfix_2021_2024.zip, открыть sql/dmt/09_export_primary.sql. Выполнить каждый из двух SELECT отдельно и сохранить primary_signals.csv и primary_references.csv в корне этого архива. Если ранее уже экспортирован полный CSV reference members на 151690 строк, можно использовать его при совпадении с текущими primary run IDs 3/4 и схемой колонок. Только чтение, скрипт отбирает актуальную версию и primary параметры.
```powershell
py -3 tests/compare_primary_exports.py primary_signals.csv primary_references.csv
```
Ожидается PASS 95200 signal states and relative deviations; structural counts and medians; PASS 151690 reference IDs, ranks, distances. Сравниваются состояния и относительные отклонения обоих типов, structural counts/medians, фактические structural peer IDs/ranks/distances; другие поля и полные строки sensitivity не утверждаются эквивалентными этим тестом. Прислать вывод (или оба CSV). Если ошибка/отличие — сохранить и исследовать.

## D. Критерий завершения и порядок GitHub
- [x] Старый запрос остановлен, новый read-only SQL полностью исполнен в PostgreSQL 18, 6.932 s, все 8 DONE и COMMIT.
- [x] Семь локальных CSV и comparator aggregate PASS, 20 сценариев сверены на уровне итогов.
- [x] Два primary CSV и comparator PASS, 95 200 состояний, 151 690 структурных ссылок.
- [x] Зафиксировать результат, расхождения и границы сравнения в PR #10.
- [ ] После явного согласия пользователя отдельно проверить актуальные базы зависимостей и разрешение конфликтов PR #8 → #9 → #10 перед merge. Никакого merge в рамках текущей фиксации.
