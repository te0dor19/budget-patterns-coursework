# Каталог метрик и агрегационных контрактов (DESIGN)

Источник физического контракта: `sql/dmt/01_install.sql`, `sql/dmt/02_pipeline.sql`, `sql/dds/01_install_dds.sql`, `sql/dmt/03_views_dq.sql`. Использовать только выбранный **один** `analysis_run_id`; 20 сценариев не являются 20 независимыми наблюдениями.

| Код | Имя / формула в принятом DMT | Единица | Grain | Статус / правило агрегации |
|---|---|---|---|---|
| nominal | `executed_rub` | руб. | run×region×year×budget×section | computed/missing; SUM только без TOTAL, по одному DDS run и без повторов по моделям |
| share | `100*executed_rub/TOTAL.executed_rub` | % | то же | не SUM и не AVG долей; для группы повторить отношение `SUM(section)/SUM(TOTAL)` при согласованном охвате |
| per_capita | `executed_rub/population.value` (indicator_id=2) | руб./чел. | то же | невозможна оценка при проблемах cross-source; для групп `SUM(expense)/SUM(population)` только совместимые записи |
| real | CPI 2021 chain required | руб. 2021 | то же | `method_unapproved`, NULL: не визуализировать значением |
| plan_execution | `100*executed_rub/approved_rub` | % | то же | для групп `100*SUM(executed)/SUM(approved)`; не мера качества услуг |
| baseline_value | медиана ровно k пригодных структурных peers либо предыдущий год | единица metric | observation×signal_type | НЕ суммировать/усреднять без исследовательского определения |
| baseline_count | число найденных reference observations | штук | observation×signal_type | для structural <k ведет к not_evaluable |
| absolute_delta | `metric_value-baseline_value` | единица metric | observation×signal_type | не агрегировать между метриками; для номинала = руб. |
| relative_delta_pct | `100*(metric_value/baseline_value - 1)` при baseline>0 | % | observation×signal_type | при NULL — не ноль; heatmap только одно metric/year/run |
| money_impact_rub | `absolute_delta` только при `metric_id=1` | руб. | observation×signal_type | характеристика масштаба, не оценка экономии или суммы, доступной к перераспределению |
| robust_score | `0.67448975*delta/MAD` при MAD>0 | условный | observation×structural | диагностическая мера, не пороговое правило сигнала |
| signal_count | `COUNT(*) FILTER(decision='signal')` | metric-cells | observation×signal_type | разбивать по above/below, не называть числом регионов |
| evaluable | `COUNT(*) FILTER(decision IN ('signal','no_signal'))` | metric-cells | observation×signal_type | знаменатель signal_rate |
| signal_rate | `signal_count / NULLIF(evaluable,0)` | доля | явная группа | при нулевом знаменателе NULL |
| directional_jaccard | `same_direction / NULLIF(union_signals_on_jointly_evaluable,0)` | доля | парные бизнес-ключи NC/NCF | противоположные сигналы входят в union; не в intersection |
| adjacent_persistence | count соседних лет с одинаковым ненулевым знаком / число совместно оцениваемых соседних пар | доля | region×section×metric×signal_type×run | год t-1 должен существовать; пропуск не 0 |
| silhouette | `(b-a)/max(a,b)` по попарным стандартизованным расстояниям | безразмерный | model×region | диагностический SQL `06_silhouette.sql`; **не** колонка DDS |
| feature_profile | avg transformed/standardized; для читаемости raw значения в `05_cluster_profiles.sql` | зависит от feature | model×cluster×feature | после `ln` при необходимости exp обратно; не выдавать standardized за исходные единицы |

Измерения: `dds.dim_region.region_id`/district/territory_scope, `dds.dim_period.year`, `dds.dim_budget_section.section_code` (14 и отдельно TOTAL), `dds.dim_budget_type.budget_type_id` (реализован один тип), `dds.clustering_model.model_code`/model_id/base_year, `dmt.analysis_run.analysis_run_id`/params, `dmt.dim_metric.metric_code`, `signal_type`, `decision`, `reason`. Пропуски: `metric_status` = computed/missing_input/zero_denominator/scope_blocked/method_unapproved; `decision` = signal/no_signal/not_evaluable/diagnostic. R033/Сириус не участвует в подтвержденных структурных и временных бюджетных решениях. Peers зависимы от `observation_id`; никогда не JOIN к общим суммам.

Референсы: `docs/ANALYTICAL_VALIDATION.md`, `docs/evidence/validation/final_numerical_acceptance_2026-12-23.md`. Главная спецификация: [DASHBOARD_DESIGN](DASHBOARD_DESIGN.md).
