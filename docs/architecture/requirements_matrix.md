# Матрица покрытия требований и критерии приемки

Статусы: **ACCEPTED** — подтверждено пользователем на локальном PostgreSQL; **CODE** — реализовано в PR #5, не подтверждено серверным запуском; **OFFLINE** — подтверждено готовыми CSV и аудитом; **TARGET** — предусмотрено спецификацией, не реализовано; **OPEN** — методический вопрос/блокер. Не смешивать статус документа с приемкой SQL.

| ID | Требование (откуда) | Покрытие / артефакт | Статус | Проверка приемки |
|---|---|---|---|---|
| R01 | ELT, PostgreSQL, Python на входе (база знаний §4) | stage.load_batch, raw; src/load/load_stage.py, stage_local_acceptance | ACCEPTED | сервер 18, две success записи; 5100/340, COPY |
| R02 | Годы 2021–24, 85 регионов (решение 20.12) | STAGE checks, ODS seed, DDS dims | ACCEPTED/OFFLINE | 340 ключей, exact Cartesian grid, report year+1 |
| R03 | 14 разделов, исполнение/назначения, без ТГВФ (20.12) | stage.treasury_raw, hist, будущий dim_budget_type/section | ACCEPTED/CODE/TARGET | 4760 разделов + 340 TOTAL, 680 сверок, исключить TOTAL из суммы |
| R04 | Изначально полный ППП/ПРз/ЦСР/КВР (16.12) | явное ограничение в 20.12, текущий ключ с разделом | OUT OF SCOPE | не обещать полную детализацию, при расширении отдельная задача и миграция |
| R05 | Повтор загрузки / SHA (STAGE) | partial unique success hash, loader | ACCEPTED | повтор SKIPPED, count неизменны; проверить hash non-null/format для success |
| R06 | Атомарность COPY и rollback | loader transaction, failed journal | CODE/OPEN | десять offline preflight PASS, искусственный rollback не проведен; при нужде тест в отдельной БД |
| R07 | Маппинг территорий (20–21.12) | ods.region + map, ods_region_map.csv | OFFLINE/CODE | 85, 170 ключей, 340 соответствий Казначейства, 7 явных алиасов; неизвестный код отклонить |
| R08 | История SCD2, раздельный год/время обработки (база §4) | две hist, partial unique, apply_pending | CODE | первоначальные 5100/340 current; новая версия только при change, NULL↔число, смена статуса, непрерывные интервалы; 06 в копии |
| R09 | Инкрементальная обработка и идемпотентность | processed_batch, apply_pending, 04_test_idempotency | CODE | 2 пакета, повтор пустой, хеш всех 7 неизменен; late older batch отклонен, измененный CSV создает версию |
| R10 | Полный lineage входного наблюдения | raw source locators, origin, две lineage | CODE | 19 DQ включая payload/origin; неизменный пакет получает наблюдение, не версию; Rosstat предел CSV |
| R11 | Контроль NULL (20.12) | статусы STAGE/ODS, DDS status, DMT reason | ACCEPTED/OFFLINE/CODE/TARGET | 320/96; 1700 NULL в 4760 статистических слотов первоначального DDS; NULL не 0 и не отсутствие строки |
| R12 | Территориальные исключения, без АО (аудит) | seed, scope | OFFLINE/CODE/TARGET | R022/R063 без АО; отдельные АО, 85; сумма без двойного учета |
| R13 | Охват R033/Сириус (21.12) | audit csv, sirius_scope.md, region_period_scope | OFFLINE/OPEN/TARGET | 45 строк sum 5833002; scope statuses для R033, исключение из confirmed peers, не вычитать время-точку из среднего |
| R14 | Единый предметный справочник региона, периода, бюджета, классификации (база §4) | DDS dim_* | TARGET | PK/UK/FK/3НФ, 85, 8 ФО, 4 периода, 1 контур, 15 кодов (14+TOTAL) |
| R15 | Справочник показателей и единиц (техревизия) | dim_indicator, dim_unit; 14 field mapping, method_version | TARGET | 14 индикаторов, ×1000 только население, индекс CPI не инфляция; сравнить output с источником; NULL |
| R16 | Факты расходов и показателей (база §4) | fact_budget_expense, fact_regional_indicator | TARGET | 5100 и 4760, уникальность ключа со snapshot, совпадение исходной версии/lineage |
| R17 | Историческое воспроизведение DDS | load_run, exact batch pair, immutable snapshots | TARGET | повтор пары/конфига SKIPPED; changed snapshot создает run; предыдущие значения и lineage идентичны; rollback не затрагивает старый success |
| R18 | Кластер и связь с регионом, 3НФ (база §4) | clustering_model, cluster, region_cluster | TARGET | 1 строка/region/model, 85 статусов, FK того же model, исключенные без cluster_no |
| R19 | Воспроизводимая кластеризация | model_feature, model_feature_value, cluster_centroid, model config, code | TARGET/OPEN | зафиксировать признаки, transform, масштабирование, seed, k, тест устойчивости; расходы не используются |
| R20 | Потребности, а не только ВРП (методология) | dim_indicator, model_feature | TARGET/OPEN | базовые признаки 2021; sensitivity с/без GRP/плотности/демографических заменителей; обосновать выбор |
| R21 | Структурные доли/расходы на душу, все разделы (гипотеза) | DMT metric_observation, v_expense_metrics | TARGET | все 14 секций, отсутствующие отмечены; 2024 population missing; Сириус scope gate; знаменатель >0, доля без TOTAL |
| R22 | Медиана аналогов, target исключить (техревизия) | signal_result+signal_reference_member, benchmark | TARGET/OPEN | все peers same model/cluster/year/section/metric, self absent, only eligible; min peers и порог обосновать |
| R23 | Временные паттерны, учет инфляции (база §5) | DMT temporal metrics/signals | TARGET/OPEN | predecessor year−1, 2021 no baseline; среднегодовой CPI весь NULL → no real-growth claim; альтернативный метод явно версионировать |
| R24 | Сигнал не неэффективность, денежная существенность | signal_result | TARGET/OPEN | решения signal/no_signal/not_evaluable/diagnostic; delta money только если метод разрешает; нулевая база → NULL |
| R25 | Воспроизводимый результат и витрина | analysis_run и шесть VIEW | TARGET | зафиксировать run/model/code/config, composition, outcome; повтор SKIPPED; новые пороги дают отдельный run; replay старого результата |
| R26 | BPMN AND Gateway (20.12) | lineage.md, apply_pending(source) | CODE/TARGET | обе ветви success после source DQ; full DQ after join; error не проходит join; общий lock сериализует ODS writes |
| R27 | ER, DFD, lineage | er_stage_ods, er_dds, er_dmt, lineage | TARGET documented | сопоставить все FK и grain с будущим DDL; DFD и детальная BPMN в следующих документах |
| R28 | Изоляция изменений (запрос пользователя) | документационный PR от main | TARGET documented | diff только docs/architecture и context/ARCHITECTURE.md; неизменны sql/stage, sql/ods, src, data; PR #5 открыт отдельно |

## Приоритеты риска и решение
| Риск | Приоритет | Мера |
|---|---|---|
| ODS не запускался на PostgreSQL | высокий до merge #5 | 01–05 и 06 только в тестовой копии для искусственной коррекции; скриншоты |
| Сириус — разные контуры бюджета и статистики | высокий для отдельных метрик | fail-closed scope, отдельная чувствительность после проверки; неприкосновенность raw |
| Среднегодовой ИПЦ / население 2024 отсутствуют | высокий для нормированных/реальных метрик | NULL + reason, доли 2024, номинальный анализ отдельно; не прокси без утверждения |
| Возрастные группы менялись по методологии | средний/высокий | методика в dim_indicator; base-year 2021, не замена фиксированным возрастам или сопоставление разных определений без оговорки |
| ODS constraints не исключают произвольные пересекающиеся закрытые интервалы и несогласованный lineage вне функции | средний | права записи, DQ + интеграционный тест, в будущем exclusion/constraint trigger после согласования |
| Mutable region mapping и справочники | средний при расширении | freeze seed; новый contract/version; не модифицировать исторический срез |
| DDS/DMT с динамическим current | высокий для научного воспроизведения | immutable source-pair snapshots и versioned analytical runs |
| Малая группа / нулевая база / выбросы | средний | явная abstention, параметры min peer, MAD/median sensitivity; не называть сигнал неэффективностью |
