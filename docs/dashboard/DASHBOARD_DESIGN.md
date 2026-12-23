# Спецификация аналитического дашборда (проект, 23.12.2026)

Статус: **DESIGN / AWAITING USER APPROVAL**. Ни приложение, ни BI-адаптер, ни новые объекты PostgreSQL не развёрнуты. Основание: main `c0815e25348ba3284678e07ababe1f92518b2cdb`, проверены DDL `sql/dds/01_install_dds.sql`, `sql/dmt/01_install.sql`, SQL `sql/dmt/02_pipeline.sql`, `sql/dmt/03_views_dq.sql`, семь `sql/validation/queries/`, `docs/ANALYTICAL_VALIDATION.md` и итоговая численная приёмка. Методологические источники проекта: переписка преподавателя и «Научно-методологическая основа исследования бюджетных расходов субъектов РФ»; не заменяют фактический DDL. Все перечисленные ниже `bi_*` — **планируемые интерфейсы**, не существующие таблицы.

## Решение об инструменте — на согласование

| Вариант | PostgreSQL 18 локально | Бесплатно / Россия | Дизайн / drilldown | Карта РФ | Git/офлайн демонстрация | Вывод |
|---|---|---|---|---|---|---|
| Power BI Desktop | Нативный PostgreSQL connector; провайдер Npgsql включён | Desktop бесплатно, сервис и распространение ограничены лицензированием/региональными условиями | Сильные штатные BI-функции | GeoJSON/shape через настраиваемые визуалы, проверять отсутствие интернет-зависимостей | PBIP/PBIX, Windows; локальная работа возможна, не все карты офлайн | Хорошо для Power BI-портфолио, менее переносим |
| Yandex DataLens | Поддержка PostgreSQL; облачному экземпляру нужен доступный из сети источник/туннель; self-hosted вариант требует отдельной проверки состава/релиза | В РФ удобен; облачный тариф/лимиты уточнять при развёртывании | Хорошие стандартные визуалы | Возможности региональных геометрий и офлайна проверить пилотом | Облачный экземпляр слабее по автономности | Сильный локальный рынок, облачная зависимость |
| Apache Superset | SQLAlchemy PostgreSQL, локальный Docker | Open source | Много графиков, native filters, SQL Lab, сложнее развернуть | GeoJSON/deck.gl и свои наборы границ с оговорками | Экспорт assets/конфиги возможен, нужен metadata backend | Сильный BI/DE, инфраструктурный оверхед |
| Metabase OSS | Нативное подключение к PostgreSQL; JAR/Docker | Open source | Быстрый старт, SQL, фильтры, drill-through; сложный научный дизайн ограничен | Custom region GeoJSON, ограниченные настройки палитры | Локально; версионирование BI-объектов менее прозрачно | Лучший быстрый BI MVP |
| Streamlit + Plotly | psycopg/SQLAlchemy, локально | Open source, независим от облака | Произвольные исследовательские экраны, drill-down реализовать кодом | Локальный GeoJSON с Plotly geo без обязательных внешних tiles | Python/SQL/GeoJSON/lockfile в Git; весь стек offline | **Рекомендация** для данного проекта при готовности поддерживать Python UI |

Ссылки: [Power Query PostgreSQL](https://learn.microsoft.com/en-us/power-query/connectors/postgresql), [Superset PostgreSQL](https://superset.apache.org/user-docs/databases/supported/postgresql/), [Metabase maps](https://www.metabase.com/docs/latest/configuring-metabase/custom-maps), [Streamlit charts](https://docs.streamlit.io/develop/api-reference/charts), [Plotly GeoJSON](https://plotly.com/python/choropleth-maps/). Возможность установки из РФ и локальная работа должны быть испытаны на компьютере пользователя; заявлений об успешном тестировании нет.

**Согласовать:** инструмент (предлагается Streamlit + Plotly; альтернатива Metabase), пять страниц, scope первого релиза, способ получения/проверки GeoJSON. Не начинать реализацию до согласования.

## Сценарии пользователя
- **U1 Исследователь расходов:** выбрать год → структура 14 разделов → регион → расход и доля → раздел → структурный сигнал.
- **U2 Исследователь сопоставимости:** выбрать NC (основной) → кластер → регион → пять фактических допустимых аналогов на выбранный год/метрику/раздел; увидеть расстояния и причину недостаточности.
- **U3 Проверка сигнала:** открыть `observation_id` → значение/медианный эталон/отклонение/decision/status → peer members → source `ods_version_id`, `run_id`, `analysis_run_id`; сравнить NCF по идентичному бизнес-ключу.
- **U4 Временной анализ:** сравнить 2021–24 → предыдущий год как эталон (2021 = no_previous_year) → временные решения → соседние годы с одинаковым знаком только при обоих evaluable.
- **U5 Проверка устойчивости:** NC/NCF, primary/sensitivity → directional Jaccard на общей области оценивания → изменения покрытия и направления → список расхождений.

## Дерево метрик (не суммировать разные ветви)
- **Бюджетный факт** `dds.fact_budget_expense.executed_rub` по `run_id,region_id,year,budget_type_id,section_code`; `TOTAL` — отдельно, не складывать с 14 разделами; `approved_rub` для план-факт.
  - Номинал `metric_id=1`: `executed_rub` (руб.); **SUM только по непересекающимся регионам/разделам одного года и снимка**, не по моделям/сценариям/метрикам.
  - Доля `metric_id=2`: `100 * section executed / TOTAL executed` (%), агрегация через повторный расчёт `100*SUM(section)/SUM(TOTAL)` на разрешённом бюджете, а не AVG/SUM долей.
  - На жителя `metric_id=3`: `executed_rub / average_population` (руб./жит.); межрегиональная агрегация по сумме расходов / сумме населения **только** при одинаковом scope; иначе недоступно.
  - Исполнение плана `metric_id=5`: `100*executed/approved` (%); агрегировать отношением сумм при согласованных уровнях.
  - Реальные `metric_id=4`: `method_unapproved`, NULL; **не визуализировать количественно**, только DQ-метка.
- **Структурный сигнал** (`signal_type='structural'`): факт `metric_value`, медиана пяти пригодных peer `baseline_value`, `absolute_delta`, `relative_delta_pct=100*(fact/baseline-1)` для положительного baseline, `money_impact_rub` только номинал; `robust_score` диагностический; решения `signal/no_signal/not_evaluable/diagnostic`; `baseline_count`; `signal_reference_member` для фактического списка.
- **Временной сигнал** (`signal_type='temporal'`): эталон = показатель предыдущего года, не предсказание; расхождения и decisions аналогично; 2021 не оценивается.
- **Качество и устойчивость**: `evaluable=count(decision IN ('signal','no_signal'))`; `above/below=count(decision='signal' AND relative_delta_pct >/<0)`; `signal_rate=count(signal)/evaluable`; directional Jaccard = количество сигналов одного направления в двух моделях / мощность объединения сигналов на **совместно оцениваемом** пространстве; отдельная категория opposite. Временной Jaccard NC/NCF=1 по устройству метода, не независимая валидация.
- Все меры помечены `analysis_run_id` и параметрами `k,q,threshold`; primary: NC 3, NCF 4 **только для принятой локальной БД**, идентификаторы не зашивать в код без разрешающей проверки fingerprint/params.

## Каталог фактических полей и ограничений

| Слой | Отношение | Реальные поля | Grain / использование |
|---|---|---|---|
| DDS | `dds.dim_region`, `dds.dim_federal_district`, `dds.dim_budget_section` | region_id,region_name,district_id,territory_scope; district_name; section_code,section_name,is_total | Справочники для фильтров и геокода. Нет геометрии/координат. |
| DDS | `dds.fact_budget_expense` | run_id,region_id,year,budget_type_id,section_code,executed_rub,approved_rub,execution_status,plan_status,ods_version_id | Регион×год×бюджет×раздел; 14 + TOTAL, строго один снимок |
| DDS | `dds.fact_regional_indicator` | run_id,region_id,year,indicator_id,value,value_status,ods_version_id | Отдельные социально-экономические признаки; не все годы complete |
| DDS | `dds.clustering_model`, `dds.region_cluster`, `dds.model_feature_value` | model_id,run_id,model_code,base_year,algorithm_params,validation_metrics; region_id,cluster_no,assignment_status,distance; feature_no,standardized_value,transformed_value,value_status | Базовые кластеры, координаты многомерных признаков. **Нет готовой PCA/UMAP 2D проекции**, нельзя маркировать случайную пару признаков как PCA. |
| DDS | `dds.scope_guard`, `dds.budget_lineage` | run_id,region_id,year,allow_structural,allow_temporal,allow_cross_source; run_id,ods_version_id | Ограничения и обратная трассировка |
| DMT | `dmt.analysis_run`, `dmt.dim_metric` | analysis_run_id,model_id,status,params,code_commit,method_version; metric_id,metric_code,metric_name,unit_id | Сценарии/метрики |
| DMT | `dmt.metric_observation` | observation_id,analysis_run_id,region_id,year,budget_type_id,section_code,metric_id,metric_value,metric_status,reason | 23800 на сценарий |
| DMT | `dmt.signal_result` | observation_id,signal_type,baseline_value,baseline_count,absolute_delta,relative_delta_pct,money_impact_rub,robust_score,decision,reason | По две проверки на observation, 47600 на сценарий |
| DMT | `dmt.signal_reference_member` | observation_id,signal_type,reference_observation_id,peer_rank,peer_distance,reference_distance | **На уровне observation**: peer зависит от года/раздела/метрики/статуса, не универсальный список пяти |
| Views | `dmt.v_expense_metrics`, `dmt.v_all_signals`, `dmt.v_structural_signals`, `dmt.v_temporal_signals`, `dmt.v_cluster_profile` | см. `sql/dmt/03_views_dq.sql` | Первичный read contract, с исходными ODS version IDs |

Фактически работают 5 метрик, но четвертая не утверждена. Денежные отклонения для доли/на душу/план-факт не складывать и не выдавать за финансовый эффект. План исполнения ≠ эффективность бюджетных расходов. Номинальные агрегаты панели не объявлять официальным итогом РФ. Форму 0503317 показывать как консолидированный бюджет **без ТГВФ**. Scope R033/Сириус и состав автономных округов соблюдать. Расходы 14 разделов можно агрегировать лишь на одинаковой бюджетной основе и без `TOTAL`.

## Пять страниц: матрица «вопрос → виджет → метрика → источник» и правила

| ID / страница | Аналитический вопрос и виджет | Источник и правила расчета | Фильтры / взаимодействия |
|---|---|---|---|
| O1 Обзор | Как изменились расходы? KPI выбранного года и линия 2021–24 | `dds.fact_budget_expense` `section_code='TOTAL'`, `executed_rub`, statuses; SELECT только один DDS run, нельзя суммировать years как годовой итог | год, бюджетный контур fixed, регион/округ, click год |
| O2 Обзор | Из чего состоят расходы? 100% stacked bars по 14 разделам | `fact_budget_expense` excluding TOTAL, разделы и `dim_budget_section`; суммы частей/правильный знаменатель TOTAL | год/регион; drill к разделу |
| O3 Обзор | Где различия? Карта регионов и топ-15 горизонтальных баров | `fact_budget_expense` TOTAL + `dim_region`, отдельно verified GeoJSON с однозначным region_id; один регион=один polygon; отсутствия серые | год, выбранная мера (номинал/на жителя при наличии), click регион |
| C1 Кластеры | Какова структура кластеров? stacked counts и таблица | `dds.region_cluster`, `dds.cluster`, `dds.clustering_model`; фильтр только успешной основной модели, assigned/excluded отдельно | NC/NCF; click кластер |
| C2 Кластеры | Чем кластеры различаются? small multiples/radar альтернативно таблица | `dmt.v_cluster_profile` (`mean_transformed,mean_standardized`); `dds.model_feature`, `dim_indicator`; единицы исходные отдельно от z-scale | модель, feature, cluster; подсказки |
| C3 Кластеры | Где регион в признаковом пространстве? 2D scatter по **двум выбранным реально существующим standardized признакам** | `dds.model_feature_value` два feature_no, join по model_id+region_id; не PCA | модель, X/Y признаки; hover ID/cluster |
| C4 Кластеры | Качество геометрии? silhouette по региону | `dds.clustering_model.validation_metrics` для сводки; для индивидуального — воспроизводимый **read-only диагностический SQL** из `sql/validation/queries/06_silhouette.sql`, либо опубликованная валидированная агрегатная выгрузка 170 строк; вычисление диагностическое, не DMT сигналы | модель, регион; не утверждать отдельную физическую колонку silhouette в DDS |
| C5 Кластеры | Кто фактические пять аналогов? таблица peer rank/distance + сравнение характеристик | `signal_reference_member` JOIN `metric_observation` target & reference, `dim_region`; ровно выбранный observation + structural, 0..k | год/раздел/metric/region/run; click peer |
| S1 Структурные | Где больше всего сигналов? KPI above/below/NA и ранжированные бары | `dmt.v_structural_signals` с выбранным analysis_run, `decision='signal'`, `relative_delta_pct`; подсчёт только на фиксированной metric | год, регион, раздел, метрика; click signal |
| S2 Структурные | В каких сочетаниях? heatmap регион×14 разделов | `v_structural_signals` **один год+метрика+run**, cell=decision/relative_delta_pct; неопределённые cell в gray/hatch | selection→S3 |
| S3 Структурные | В чём отклонение? diverging fact–baseline bars + evidence table | `v_structural_signals` `metric_value,baseline_value,relative_delta_pct,robust_score,baseline_count`; `signal_reference_member` | observation_id → peer list → lineage |
| T1 Временные | Как менялась величина? Линия 2021–24 факт и предыдущий год | `dmt.v_temporal_signals` `metric_value,baseline_value`; 2021 baseline NULL, линия эталона только с 2022 | регион/раздел/метрика/analysis_run |
| T2 Временные | В какие годы сигналы? temporal heatmap и year-on-year bars | `v_temporal_signals` `decision,relative_delta_pct,reason`; из-за отсутствия дефлятора все изменения **номинальные** или долей/нормированных, без реального роста | click year & section |
| T3 Временные | Повторяются ли знаки? streak matrix / adjacent pairs | Сохранённая логика `sql/validation/queries/03_persistence.sql` с read-only view/CTE; только соседние оцениваемые годы; не считать 2021 временным сопоставлением | регион, раздел, metric, model |
| R1 Устойчивость | Сходятся ли NC/NCF? directional agreement matrix + Jaccard KPI | `sql/validation/queries/01_directional_agreement.sql` (validated); join двух `signal_result` по бизнес-ключу, не observation_id; jointly evaluable | год/раздел/метрика; structural по умолчанию |
| R2 Устойчивость | Какие параметры влияют? small multiples sensitivity | 20 реально существующих `dmt.analysis_run`, параметры jsonb, `signal_result`; SQL `sql/validation/queries/07_sensitivity.sql`; временные данные нельзя выдавать за независимые NC/NCF | переключатель «основные»/«дополнительные», k,q,threshold |
| R3 Устойчивость | Почему меняется покрытие? status stacked bars и таблица расхождений | `metric_observation.metric_status`, `signal_result.decision,reason,baseline_count`, scope flags; не смешивать not_evaluable, diagnostic, no_signal | выбранные сопоставляемые runs, click observation |

**Агрегационный контракт:** (1) декартово произведение двух моделей/20 сценариев никогда не входит в суммы расходов; (2) один факт DDS имеет 5 metric rows и 2 signal rows — прежде чем суммировать бюджет, брать DDS base grain или metric_code='nominal' AND один analysis_run/тип; (3) `COUNT(*)` сигналов — число метрика-наблюдений, НЕ число уникальных субъектов или бюджетных нарушений; (4) при нескольких годах не представлять сумму как «годовые расходы»; (5) для ранжирования финансового масштаба пользоваться только nominal `money_impact_rub`, без суммирования «потенциалов» по моделям, годам и перекрывающимся основаниям.

## Статусы и единая визуальная семантика

`signal` + above = янтарно-красный #B45309, below = синий #2563EB; эти цвета обозначают **направление**, не «плохой/хороший». `no_signal` = нейтральный зелёно-серый #64748B (не нуль); `not_evaluable` = светло-серый #CBD5E1 с штриховкой; `diagnostic` = фиолетовый #7C3AED; missing_input/scope_blocked/method_unapproved различать tooltip и подписями. Номинал — рубли, доля/исполнение/дельта — %, относительная дельта — **процентные пункты только при сравнении долей**, для относительного изменения использовать %. `NULL` никогда не заменять 0. `threshold_pct=15` — эвристический, не правовой порог.

## Фильтры и сквозные переходы

| Фильтр | Обзор | Кластеры | Структура | Время | Устойчивость |
|---|---|---|---|---|---|
| DDS run | фиксирован | фиксирован | через model | через model | одинаковый для сопоставляемых |
| analysis_run / модель | независим от номинальных расходов | NC/NCF | **обязательный** | один из primary, без дубля | строго пара primary или отдельные sensitivity |
| Год | single/range для линии | base_year модели=2021, не перекластеризовать на 2024 | single | 2021–24 | single/all с явной группировкой |
| Регион/округ | да | да | да | да | да |
| Раздел | да | обязателен для фактических аналогов | да | да | да |
| Метрика | fixed numerator/dimension rules | для фактических аналогов | **одна** | **одна** | **одна** |
| Тип сигнала | — | structural | structural | temporal | structural default / temporal diagnostic |
| Сценарий | — | primary | primary | primary | primary vs explicit alternatives |

Переход: `O3.region_id + O2.section_code + year` → `S2` → `S3.observation_id` → `C5.peer members` → `ods_version_id` и `dds.budget_lineage`. Ссылки состояния по бизнес-ключу, не по автоинкрементному ID между разными снимками.

## Wireframes (схематично, не реальные данные)
```text
[Навигация: Обзор | Кластеры | Структура | Время | Устойчивость]  [DDS snapshot / analysis run / метод / версия]
[Год ▾] [Регион/ФО ▾] [Раздел ▾] [Метрика ▾] [NC/NCF ▾] [Сброс]
ОБЗОР:       [Итого nominal] [Изменение к 2021 (nominal)] [Охват/NULL] [Период] 
             [Линия расходов 2021--24             ][Структура 14 разделов]
             [GeoJSON-карта РФ                    ][Регионы: ранжирование]
КЛАСТЕРЫ:    [Число назначенных/исключенных] [silhouette summary / diagnostic]
             [Кластеры NC/NCF][Профили признаков] [Scatter X,Y (НЕ PCA)]
             [Выбранный регион] [5 фактических peer + distances + status]
СТРУКТУРА:   [above] [below] [no_signal] [not_evaluable/diagnostic]
             [Heatmap регион × раздел] [TOP сигналов]
             [Факт vs медиана] [Peer list] [Причины + lineage]
ВРЕМЯ:       [Линия регион/раздел/метрика] [YoY nominal]
             [Heatmap годов] [Повторяемость соседних лет] [Статусы]
УСТОЙЧИВОСТЬ:[Directional Jaccard] [Совместная оцениваемость] [Opposite]
             [NC×NCF состояния] [20 сценариев (отдельный режим)]
             [Покрытие/NA] [Таблица расхождений с drill to signal]
```

## Архитектура подключения и безопасность

```mermaid
flowchart LR
 A[Факты и версии: STAGE/ODS/DDS] --> B[DMT сигналы + существующие views]
 B --> C[Предлагаемая schema bi_read: только SELECT VIEW, по необходимости]
 C --> D[BI backend: локальный Streamlit или согласованная BI система]
 D --> E[Браузер localhost]
 F[Проверенный локальный GeoJSON: region_id] --> D
 G[Read-only role, statement_timeout, ограничение строк] --> C
```

Не давать BI роль с INSERT/UPDATE/DELETE/TRUNCATE/CREATE на принятых схемах, не давать STAGE/ODS RAW по умолчанию; detail lineage доступен контролируемыми точечными SELECT. Пароли — `.env` вне Git; `.env.example` без секрета; параметризованный SQL, закрытые порты DB, минимальные права, локальный запуск без публичной публикации. Версии Python/SQL/UI/GeoJSON фиксировать в Git, экспортные снимки и исходные артефакты не подменять. Индексы/материализация — **только после** EXPLAIN ANALYZE и отдельного согласования, без вмешательства в принятые слои.

## Предлагаемые read-only SQL интерфейсы (контракты, НЕ миграции)
- `bi_read.v_budget_overview`: SELECT базовых `dds.fact_budget_expense` + `dds.dim_region` + `dds.dim_budget_section` + `dds.load_run`; выполняет **один run_id** и отдельно `TOTAL`.
- `bi_read.v_signal_detail`: SELECT только `dmt.v_all_signals` (без peer JOIN; 1 row на observation_id,signal_type); сохраняет `analysis_run_id, model_id, run_id, expense_ods_version_id, population_ods_version_id, decision, metric_status`.
- `bi_read.v_signal_peers`: SELECT `dmt.signal_reference_member` JOIN target/ref `dmt.metric_observation`, `dds.dim_region`, с ключами и distances; для приложения join **только при выборе конкретного observation_id** — не подключать к агрегатам сигнала.
- `bi_read.v_cluster_members`: SELECT `dds.region_cluster` + `dds.clustering_model` + `dds.dim_region`; сводные атрибуты без изменения fit.
- `bi_read.v_model_agreement`: сравнение состояния пары primary по `region_id,year,budget_type_id,section_code,metric_id,signal_type` с фильтром совместной оцениваемости; входные `analysis_run_id` выбираются явно.
- `bi_read.v_sensitivity_summary`: группировка DMT по `analysis_run_id,model_id,params,signal_type,metric_id,decision`; не пересчитывает сигналы.
- `bi_read.v_silhouette_diagnostic`: опционально вычисляемый **диагностический** SELECT из принятого `06_silhouette.sql`; требует bench на локальной БД либо использовать проверенный CSV 170 строк с provenance. Не новая DMT метрика.

**Примеры параметризуемых SELECT** (запросы проектные; не исполнялись на локальной БД):
```sql
-- Обзор: итог отдельно от функциональных разделов
SELECT f.year,r.region_id,r.region_name,f.executed_rub,f.execution_status,f.ods_version_id
FROM dds.fact_budget_expense f JOIN dds.dim_region r USING(region_id)
WHERE f.run_id = :dds_run_id AND f.budget_type_id=1 AND f.section_code='TOTAL'
  AND f.year BETWEEN :year_min AND :year_max;

-- Детализация одного структурного сигнала (уже рассчитанная DMT медиана)
SELECT observation_id,analysis_run_id,run_id,region_id,year,section_code,metric_code,metric_value,
       metric_status,baseline_value,baseline_count,relative_delta_pct,money_impact_rub,decision,
       signal_reason,expense_ods_version_id,population_ods_version_id
FROM dmt.v_structural_signals
WHERE analysis_run_id=:analysis_run_id AND observation_id=:observation_id;

-- Фактический состав именно этого structural benchmark
SELECT m.peer_rank,p.region_id,r.region_name,p.metric_value AS reference_value,
       m.peer_distance,m.reference_distance,m.reference_observation_id
FROM dmt.signal_reference_member m
JOIN dmt.metric_observation p ON p.observation_id=m.reference_observation_id
JOIN dds.dim_region r ON r.region_id=p.region_id
WHERE m.observation_id=:observation_id AND m.signal_type='structural'
ORDER BY m.peer_rank;
```

**Критично:** реализация DB-API должна использовать поддерживаемый синтаксис placeholders параметров (`%(dds_run_id)s` для psycopg), а не буквально `:dds_run_id`, если выполняет SQL без SQLAlchemy.

## Приёмка проектирования и будущей реализации

**Дизайн-DoD:** [x] источники до поля и grain; [x] сценарии и матрица; [x] 5 wireframes; [x] инструменты и выбор на согласование; [x] доступы/план; [ ] письменное утверждение пользователем; [ ] географический shape с проверкой 85 region IDs; [ ] окончательный выбор требуемых дополнительных views.

**Техническая приёмка после согласования:** [ ] локальный PostgreSQL18 read-only коннект; [ ] 5 страниц, фильтры и deep links; [ ] число DMT rows и 20 scenarios воспроизведено; [ ] primary 7625/7536 структурных и 4512 временных; [ ] directional Jaccard≈.803021148 с корректным denominator; [ ] baseline и peer rank сошлись с DMT (включая недостаточное число peers); [ ] TOTAL без двойного счёта; [ ] проверены scope и NULL; [ ] ни одного SQL write; [ ] время P95 ≤3 сек обычные фильтры и ≤8 сек detail на оговорённом компьютере (целевые, не измеренные); [ ] 10 последовательных интерактивных действий без сбоев; [ ] демонстрация без внешнего интернета; [ ] 85 региональных ключей согласованы с GeoJSON.

**Пользовательская приёмка:** [ ] от overview к signal→peers→lineage не более 5 осмысленных действий после выбора региона; [ ] легенда не трактует минус как неэффективность; [ ] при NULL показывает «нет данных» / «не оценивается» и причину; [ ] исследователь умеет воспроизвести top-10 с сохранённой моделью и годом; [ ] экспорт с параметрами и происхождением.

## План после согласования

1. Утвердить технологию, экраны и фокус первой демонстрации (предлагается NC structural, 2024, образование/культура как раскрываемые направления; остальные доступные разделы не исключаются).
2. Проверить schema-only SQL и read-only роль на локальном PostgreSQL 18; получить подтверждённый GeoJSON, согласовать территориальные ключи.
3. Реализовать только `bi_read` views и безопасный локальный коннектор, тесты grain/rows/fingerprints; DMT не трогать.
4. Реализовать обзор и цепочку структурных сигналов → peer/lineage как основной вертикальный сценарий; далее кластеры, время и чувствительность.
5. Пройти локальную UI/SQL приёмку; сделать скриншоты для пояснительной записки; обновить evidence и GitHub отдельным PR с согласованием merge.

**Ограничения доказательности:** 20 сценариев агрегатно сверены, но не построчно; primary сверены лишь заявленные поля. Реальные расходы и CPI цепь не утверждены. Локальная загрузка BI и профили производительности не выполнены. Преподаватель разрешила обновляемый дашборд как финальную визуализацию при выполнении методических требований, но указала отдельно согласовывать объём курсовой с руководителем и избегать несоразмерных обещаний/SLA.
