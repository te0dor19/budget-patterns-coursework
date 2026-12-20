# Фактическая физическая схема и ревизия
Источник: SQL main 8079f7b / PR #5 7c1695d. Типы PostgreSQL; NN = NOT NULL, ? = допускает NULL; PK/UK/FK приводятся точно по DDL. Не предполагается, что локальная база пользователя имеет все эти ограничения: проверить через каталог pg_constraint после установки.

## STAGE (3 таблицы, принято пользователем)
| таблица, зерно | атрибуты (имя:тип, nullable) | ключи и ограничения |
|---|---|---|
| stage.load_batch — попытка загрузки | batch_id:bigint identity; source_system:text NN; source_file:text NN; file_sha256:text ?; started_at:timestamptz NN default now; finished_at:timestamptz ?; rows_loaded:bigint ?; status:text NN default running; error_message:text ? | PK(batch_id), частичный UK(source_system,file_sha256) WHERE status=success; source treasury/rosstat; running/success/failed; rows_loaded≥0 |
| stage.treasury_raw — строка раздела в пакете | batch_id:bigint NN; csv_row_number:integer NN; year:smallint NN; treasury_code:text NN; section_code:text NN; section_label:text ?; executed_rub,approved_rub:numeric(20,2) ?; execution_status,plan_status:text NN; source_report_date:date NN; source_archive,source_inner_archive,source_file,source_sheet:text NN; source_row:integer ?; execution_column,plan_column:integer NN; source_sha256,source_region_label,source_financial_authority,source_oktmo:text NN | PK(batch_id,year,treasury_code,section_code); UK(batch_id,csv_row_number); FK batch_id→load_batch; 2021–24, code 2 digits, 14 разделов+TOTAL; отчет 01.01 следующего года; reported iff сумма not null; absent_row iff source_row null; TOTAL reported |
| stage.rosstat_raw — статистический регион-год в пакете | batch_id:bigint NN; csv_row_number:integer NN; region:text NN; year:smallint NN; 14 numeric показателей (см. таблицу ниже) | PK(batch_id,region,year); UK(batch_id,csv_row_number); FK batch_id→load_batch; непустое region, 2021–24 |
| stage.treasury_quality (VIEW) | batch_id,region_years,regions,years,row_count,failed_region_years,max_execution_diff_rub,max_plan_diff_rub,execution_blank,absent_rows,plan_blank,passed | проверяет 5100/340/85/4, 15 позиций, TOTAL, равенство сумм; NULL не превращается в 0 |
| stage.rosstat_quality (VIEW) | batch_id,row_count,regions,years,missing_population_mean,missing_density,missing_age_0_17,missing_age_65_plus,missing_annual_cpi,passed | проверяет 340/85/4, обязательные демографические 2021–23 и плотность 2021 |

Кратность: load_batch 1→0..N для каждого raw; каждый raw имеет один batch, фактический тип определяет Python и DQ, не FK. SKIPPED — результат загрузчика, не status в таблице: новая запись не нужна. Частичный UK не ограничивает NULL hash; hash проверяется в загрузчике. Два пакета, 5100+340, PASS, SKIPPED и неизменность чисел подтверждены пользователем; тест искусственного отката не проведен.

## ODS (7 таблиц PR #5)
| таблица, зерно | атрибуты | ключи и ограничения |
|---|---|---|
| ods.region — регион | region_id:text NN; region_name:text NN; federal_district:text NN; territory_scope:text NN | PK(region_id), UK(region_name); Rddd; scope subject/excludes_autonomous_okrugs |
| ods.region_source_map — ключ источника | source_system:text NN; source_key:text NN; region_id:text NN; audit_source_label:text NN | PK(source_system,source_key), UK(source_system,region_id), FK region_id→region; ровно 85×2 fixed seed |
| ods.processed_batch — успешно обработанный пакет | batch_id:bigint NN; source_system:text NN; processed_at:timestamptz NN; input_rows,inserted_keys,changed_keys,unchanged_keys:bigint NN | PK/FK batch_id→stage.load_batch; положительный input_rows, счетчики≥0 и сумма=input_rows |
| ods.budget_expense_hist — версия регион-год-раздел | version_id:bigint identity; region_id:text NN; year:smallint NN; section_code:text NN; section_label:text ?; executed_rub,approved_rub:numeric(20,2) ?; execution_status,plan_status:text NN; source_report_date:date NN; valid_from:timestamptz NN; valid_to:timestamptz ?; is_current:boolean generated; origin_batch_id:bigint NN; origin_csv_row_number:integer NN | PK(version_id), FK region_id→region, FK(origin_batch_id,origin_csv_row_number)→stage.treasury_raw(batch_id,csv_row_number); UK(region_id,year,section_code,valid_from); част. UK(region_id,year,section_code) WHERE valid_to IS NULL; valid_to>valid_from, год/код/статус/дата checks |
| ods.regional_indicator_hist — версия регион-год | version_id:bigint identity; region_id:text NN; year:smallint NN; 14 numeric показателей; valid_from:timestamptz NN; valid_to:timestamptz ?; is_current:boolean generated; origin_batch_id:bigint NN; origin_csv_row_number:integer NN | PK(version_id), FK region_id→region, FK(origin_batch_id,origin_csv_row_number)→stage.rosstat_raw(batch_id,csv_row_number); UK(region_id,year,valid_from); част. UK(region_id,year) WHERE valid_to IS NULL; interval check |
| ods.treasury_lineage — наблюдение в пакете | batch_id:bigint NN; csv_row_number:integer NN; version_id:bigint NN | PK(batch_id,csv_row_number); FK к raw по тому же UK; FK batch_id→processed_batch; FK version_id→budget_expense_hist; index(version_id) |
| ods.rosstat_lineage — наблюдение в пакете | batch_id:bigint NN; csv_row_number:integer NN; version_id:bigint NN | аналогично FK к rosstat_raw, processed_batch, regional_indicator_hist |
| treasury_input / rosstat_input (VIEW) | mapped raw business attributes, batch_id, csv_row_number | inner join mapping, source keys exact (не OKTMO) |
| treasury_current / rosstat_current (VIEW) | все поля соответствующей hist | valid_to IS NULL |

Кратности: region 1→0..N версий каждого факта; 1→0..2 map (exactly 2 — seed/качество); stage.batch 1→0..1 processed; hist 1→0..N lineage (после успешной обработки 1..N), raw 1→0..1 lineage; каждый hist имеет ровно одну исходную raw-строку, FK не требует уникальность обратного направления, проверка origin в DQ. Каждый lineage связан с одним processed и одной версией. Никаких FK между версиями двух источников.

### Полный реестр 14 numeric показателей STAGE и ODS/контракт DDS
| исходное поле (точное имя в SQL) | NN | единица исходная → DDS | правило/пропуск |
|---|---|---|---|
| population_year_end_thousand | нет | тыс. человек → человек ×1000 | 85 NULL 2024 |
| population_annual_mean_thousand | нет | тыс. человек → человек ×1000 | 85 NULL 2024; знаменатель расходов |
| urban_share_pct | нет | % → % | 85 NULL 2024 |
| below_working_age_pct | нет | % → % | 85 NULL 2024; не возраст 0–17 |
| above_working_age_pct | нет | % → % | 85 NULL 2024; не 65+ |
| cpi_dec_dec_pct | да | индекс % → индекс % | 100 = без изменения; не среднегодовой |
| fixed_basket_rub | да | руб → руб | стоимость фиксированного набора |
| fixed_basket_relative_rf_pct | да | % к РФ → % к РФ | 100 = значение РФ |
| grp_per_capita_rub | да | руб/чел → руб/чел | из отдельного подготовленного ВРП CSV |
| land_area_km2_2021 | да | км² → км² | площадь базы 2021, повторена по годам, не суммировать |
| density_land_2021_person_km2 | нет | чел/км² → чел/км² | расчетная плотность 2021; 255 NULL |
| age_0_17_pct | нет | % → % | 340 NULL, не подменять возрастом трудоспособности |
| age_65_plus_pct | нет | % → % | 340 NULL |
| cpi_annual_average_pct | нет | индекс % → индекс % | 340 NULL; обязательный для предпочтительного дефлятора |

## SCD2, инкремент, проверка рисков
- `ods.apply_pending(p_source)` берет success и passed; полный снимок 5100/340, 340 region-year, неизвестный ключ блокирует. Сортирует batch_id, отвергает late older batch; один advisory xact lock на ODS, optional source. Сравнение ROW IS DISTINCT FROM учитывает NULL и метку раздела; версия закрывается с valid_to=ts и новая с valid_from=ts; `ts` монотонен по processed_at. Валидность — время обработки, не год, не ретроактивная дата отчета. Функция атомарна на вызов; не перезаписывает историю. Повторный пакет пропускается, повторно наблюдаемая неизменная версия связывается новым lineage.
- DQ 19 запросов: покрытие, metadata, lineage payload/origin, интервалы contiguous, latest match, TOTAL; idempotency сравнивает хеши семи таблиц. В PR есть изолированный тест 06 измененных наблюдений. Ни один серверный ODS-тест не подтвержден.
- Статический аудит: частичный уникальный индекс гарантирует <=1 current, но не запрещает пересечение любых закрытых исторических интервалов вне функции; DQ выявляет разрыв/пересечение/последнюю незакрытую историю. Для текущего MVP ограничить запись ролью загрузчика, тестировать функции; возможный EXCLUDE или constraint trigger — отдельная миграция, не в этом PR.
- processed_batch.source_system повторяет load_batch.source_system (техническая денормализация), FK не проверяет совпадение; DQ проверяет. raw-source discriminator также не enforce FK, контроль загрузчика. FK lineage на raw и версию по отдельности не гарантируют одинаковый business key/payload; DQ это проверяет. Сторонние UPDATE исторических строк запрещены эксплуатационной политикой, не отдельным trigger.
- SHA успешной загрузки nullable в DDL STAGE. Проверить локальный фактический DDL, hash non-null/format для success, запрет UPDATE/DELETE raw/versions, закрытие интервалов только loader. Не считать гарантированным уже сейчас. Искусственный rollback STAGE не выполнен.
- Фиксированный seed не версионируется и допускает только 1 alias per source×region. Это корректно для одного CSV на источник в текущей панели; новые названия/изменения границ/периоды требуют явной версии mapping и миграции, а не silent UPDATE.
- DQ PASS не равно полноте методологии: пропуски населения, плотности и возраста/ИПЦ остаются, Сириус нерешен в текущем SQL. В DDS решения scope и lineage добавляются отдельно.
- Lineage treasury до архива/листа/строки/колонки и хеша; rosstat — только до готовой строки объединенного CSV и хеша пакета, нет per-indicator первичного листа/формулы. В DDS сохранять этот предел честно, каталожный locator не выдавать за доказанный row-level lineage.
- 3НФ не является целью STAGE; повторяются исходные label/authority. ODS wide typed snapshot — намеренно упрощен, region федеральный округ/строка, section_label повторяется, source_system денормализован. Предметные справочники нормализуются в DDS. Никакого утверждения, что все слои строго 3НФ.

### Каталожные locator и методика для наполнения dim_indicator
Из README подготовленного `rosstat_data_check_2021_2024.zip`, не из повторного парсинга:
| поле | locator / методика |
|---|---|
| population_year_end_thousand | Росстат раздел 1, лист 1.1 |
| population_annual_mean_thousand | раздел 1, 1.2 |
| urban_share_pct | раздел 1, 1.3, на конец года |
| below_working_age_pct | раздел 1, 1.6.1 |
| above_working_age_pct | раздел 1, 1.6.3; 2021–22 мужчины 62+, женщины 57+, 2023 мужчины 63+, женщины 58+; определение меняется, базовый год 2021 |
| cpi_dec_dec_pct | раздел 20, 20.1 |
| fixed_basket_rub | раздел 20, 20.3.1 |
| fixed_basket_relative_rf_pct | раздел 20, 20.3.2 |
| grp_per_capita_rub | предоставленный rosstat_vrp_per_capita.csv, ранее полученный из HTML |
| land_area_km2_2021 | Росреестр, доклад о землях 2021, приложение 2, стр. 174–179, на 01.01.2022, исходные тыс. га ×10 уже в CSV; индексированная копия, PDF не скачан, не общая площадь с морскими водами |
| density_land_2021_person_km2 | derived: population_year_end_thousand(2021)×1000 / land_area_km2_2021; не официальная серия Росстата |
| age_0_17_pct, age_65_plus_pct, cpi_annual_average_pct | источники не подтверждены в подготовленном CSV, locator обозначить unavailable, NULL; не придумывать первичный источник |

Каталожный метод не является row-level lineage. Для изменения определения по годам (как трудоспособный возраст) явно фиксировать описание/ограничение в method_text, не выдавать тренд за сопоставимый.
