# Матрица покрытия и акцептанс дизайн-этапа

Статус: SPECIFIED / NOT IMPLEMENTED. Это не результаты UI тестов. Полные источники, фильтры, схемы и wireframes: [DASHBOARD_DESIGN.md](DASHBOARD_DESIGN.md).

| Req | Вопрос/сценарий | Визуализация | Источник | Проверка / состояние |
|---|---|---|---|---|
| BI01 | U1 Из чего состоит бюджет и как менялся? | Total KPI, timeline, 14-section stack | `dds.fact_budget_expense`, `dim_budget_section` | Один DDS snapshot, TOTAL не смешивается с разделами — SPECIFIED |
| BI02 | U1 Сопоставление 85 регионов | карта, bars | `dds.dim_region`, `fact_budget_expense`, внешняя проверенная GeoJSON | Геометрия отсутствует в DDS; GeoJSON BLOCKED до проверки ключей |
| BI03 | U2 Как устроены NC и NCF? | cluster count, feature profile, scatter | `dds.region_cluster`, `model_feature_value`, `dmt.v_cluster_profile` | Только реальные координаты 2 признаков, не PCA — SPECIFIED |
| BI04 | U2 Насколько хороши кластеры? | silhouette region/summary | `dds.clustering_model.validation_metrics`, `sql/validation/queries/06_silhouette.sql` | Диагностика offline, не новая колонка DMT — SPECIFIED |
| BI05 | U2 У кого пять аналогов? | ranked peer table, distances | `dmt.signal_reference_member` + reference `metric_observation` | Список на конкретное observation_id; возможно <5 — SPECIFIED |
| BI06 | U3 Где существенные отклонения? | signal KPI, heatmap, top-10 | `dmt.v_structural_signals` | Один primary analysis_run + metric/year; отдельно NA — SPECIFIED |
| BI07 | U3 Как доказать происхождение значения? | fact vs benchmark + detail | `dmt.v_all_signals`, `dds.budget_lineage`, ODS version IDs | Доказать цепочку по ID, не «графическое предположение» — SPECIFIED |
| BI08 | U4 Какие изменения повторялись? | line, YoY, adjacent-pair matrix | `dmt.v_temporal_signals`, `sql/validation/queries/03_persistence.sql` | Только nominal, 2021 без predecessor — SPECIFIED |
| BI09 | U5 Сходство NC/NCF | agreement matrix, Jaccard, opposite | `sql/validation/queries/01_directional_agreement.sql` | denominator jointly evaluable, temporal Jaccard не независим — SPECIFIED |
| BI10 | U5 Как чувствительны 20 сценариев? | sensitivity grouped bars, coverage | `dmt.analysis_run`, `sql/validation/queries/07_sensitivity.sql` | Разделить primary и alternatives; 20 агрегатных сценариев — SPECIFIED |
| BI11 | Не ошибиться со статусами | colors, status tooltip, NULL panel | `dmt.metric_observation.metric_status`, `signal_result.reason` | missing ≠ no_signal ≠ zero ≠ diagnostic — SPECIFIED |
| BI12 | Применять научный метод без переписывания | read-only adapter | `dds`, `dmt`, предложенный `bi_read` | Нет прав записи, не трогать data/SQL STAGE→DMT — DESIGN |
| BI13 | Защита offline | локальный UI, код в Git | будущая BI реализация + GeoJSON | Демонстрация без сетевых tiles — NOT TESTED |
| BI14 | Удобство drill-down | region→section→signal→peers→lineage | бизнес-ключ + observation_id, run provenance | Путь ≤5 действий — NOT TESTED |
| BI15 | Производительность | p95 обычный ≤3s, detail ≤8s | будущая реализация | Целевые критерии, ещё без бенчмарка — NOT TESTED |

Критерий завершения **данного** PR: документация содержит обоснованный выбор, пять страниц и источники до поля, формулы, интеракции, ограничения, SQL контракты, схему, wireframes, план и тесты. Отдельное одобрение пользователя по BI/экранам/геоданным обязательно перед кодированием и merge. Согласованная методология NC/NCF не меняется.
