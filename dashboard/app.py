"""Local research dashboard — first vertical slice, no writes or recalculation."""
import pandas as pd
import plotly.express as px
import plotly.graph_objects as go
import streamlit as st

from contract import (ContractError, METRICS, DECISIONS, direction, fmt,
                      summarize_totals, validate_peers, lineage_keys, directional_agreement)
from db import snapshot
import queries as q

PAGES = ["Обзор расходов", "Кластеры и аналоги", "Структурные паттерны",
         "Временные паттерны", "Устойчивость"]
COLORS = {"Выше эталона": "#B45309", "Ниже эталона": "#2563A0",
          "Нет сигнала": "#64748B", "Не оценивается": "#B8BEC7", "Диагностика": "#8064A2"}


def compact(value, unit):
    if value is None:
        return "Нет данных"
    if unit == "₽":
        for divisor, suffix in ((10**9, "млрд ₽"), (10**6, "млн ₽"), (10**3, "тыс. ₽")):
            if abs(value) >= divisor:
                return fmt(value / divisor) + " " + suffix
    return fmt(value) + " " + unit


def status_label(value):
    return {"computed": "Рассчитано", "reported": "Опубликовано",
            "blank": "Нет данных", "not_evaluable": "Не оценивается", "signal": "Выявлен сигнал", "no_signal": "Нет сигнала", "diagnostic": "Диагностика", "method_unapproved": "Метод не утверждён", "scope_blocked": "Несопоставимый охват", "missing_input": "Нет исходных данных", "zero_denominator": "Нулевой знаменатель"}.get(value, value)


def display_frame(rows):
    frame = pd.DataFrame(rows)
    labels = {"year": "Год", "region_id": "Код региона", "region_name": "Регион",
              "section_code": "Код раздела", "section_name": "Раздел",
              "executed_rub": "Фактические расходы, ₽", "approved_rub": "План, ₽",
              "execution_status": "Статус расходов", "plan_status": "Статус плана",
              "metric_status": "Статус показателя", "value_status": "Статус значения",
              "peer_rank": "Ранг аналога", "peer_distance": "Расстояние в модели",
              "reference_distance": "Расстояние в NC", "metric_value": "Значение показателя",
              "metric_code": "Показатель", "run_id": "Запуск DDS",
              "analysis_run_id": "Запуск DMT", "reference_observation_id": "Наблюдение аналога",
              "ods_version_id": "Версия ODS", "observed_batch_id": "Пакет наблюдения",
              "observed_csv_row_number": "Строка наблюдения CSV",
              "origin_batch_id": "Исходный пакет", "origin_csv_row_number": "Исходная строка CSV",
              "file_sha256": "SHA-256 файла", "baseline_value": "Эталон", "relative_delta_pct": "Отклонение, %", "decision": "Решение", "signal_reason": "Причина решения", "cluster_no": "Номер кластера", "cluster_name": "Кластер", "feature_no": "Номер признака", "indicator_id": "Код показателя", "observed_count": "Число наблюдений", "eligible_count": "Пригодные наблюдения", "mean_standardized": "Среднее стандартизованное значение", "model_code": "Модель", "k": "Число аналогов", "q": "Квантиль", "threshold": "Порог, %", "above": "Выше эталона", "below": "Ниже эталона", "evaluable": "Оцениваемые наблюдения"}
    for column in frame.columns:
        if column.endswith("_status") or column == "decision":
            frame[column] = frame[column].map(status_label)
        if column == "metric_code":
            frame[column] = frame[column].map(lambda v: METRICS.get(v, (v, ""))[0])
        if column == "year" or column.endswith("_id") or column.endswith("_row_number"):
            frame[column] = frame[column].map(lambda v: str(v) if pd.notna(v) else "Нет данных")
    return frame.rename(columns=labels)


def go_to(page):
    st.session_state["page"] = page


def chart(fig):
    fig.update_layout(template="plotly_white", margin=dict(l=12, r=15, t=25, b=25))
    st.plotly_chart(fig, use_container_width=True, config={"displaylogo": False})


def table(rows):
    if rows:
        st.dataframe(display_frame(rows), hide_index=True, use_container_width=True)
    else:
        st.info("Нет записей для выбранного среза.")


def overview(db, run, year, region, sections):
    st.header("Обзор бюджетных расходов")
    st.caption("Консолидированные бюджеты без ТГВФ · номинальные рубли · 85 аналитических территорий. Сумма не является официальным итогом РФ.")
    totals = db.read(q.TOTALS, run["run_id"])
    annual = [r for r in totals if r["year"] == year]
    value, n, count = summarize_totals(annual)
    if count != 85:
        raise ContractError("Ожидалось 85 региональных TOTAL за год.")
    selected = [r for r in annual if r["region_id"] == region]
    if len(selected) != 1:
        raise ContractError("Неоднозначный TOTAL выбранного региона.")
    a, b, c = st.columns(3)
    a.metric("Сумма опубликованных расходов, млрд ₽", fmt(None if value is None else value / 10**9))
    b.metric("Охват регионов", f"{n} / {count}")
    c.metric("Расходы региона, млрд ₽", fmt(None if selected[0]["executed_rub"] is None else selected[0]["executed_rub"] / 10**9))
    trends = []
    for y in sorted({r["year"] for r in totals}):
        s, observed, all_rows = summarize_totals([r for r in totals if r["year"] == y])
        trends.append({"Год": str(y), "млрд ₽": None if s is None else float(s / 10**9),
                       "Покрытие": f"{observed}/{all_rows}"})
    left, right = st.columns(2)
    with left:
        st.subheader("Годовая динамика расходов")
        chart(px.line(trends, x="Год", y="млрд ₽", markers=True, hover_data=["Покрытие"]))
    with right:
        st.subheader("Регионы за выбранный год")
        ranking = [{"Регион": r["region_name"], "млрд ₽": float(r["executed_rub"] / 10**9),
                    "ID": r["region_id"]} for r in annual if r["executed_rub"] is not None]
        ranking.sort(key=lambda r: r["млрд ₽"], reverse=True)
        chart(px.bar(ranking[:15][::-1], x="млрд ₽", y="Регион", orientation="h", hover_data=["ID"]))
        if ranking:
            ranked_id = st.selectbox("Выбрать регион из ранжирования", [r["ID"] for r in ranking],
                                     format_func={r["ID"]: r["Регион"] for r in ranking}.get)
            st.button("Открыть регион", on_click=lambda: st.session_state.update(region=ranked_id), key="rank_open")
        st.caption("Топ-15; полная таблица ниже. Карта отложена до проверки GeoJSON.")
        with st.expander("Все регионы и статусы"):
            table(annual)
    st.subheader("14 функциональных разделов выбранного региона")
    section_data = [{"Раздел": r["section_name"], "млрд ₽": None if r["executed_rub"] is None else float(r["executed_rub"] / 10**9),
                     "Статус": status_label(r["execution_status"])} for r in sections]
    chart(px.bar(section_data[::-1], x="млрд ₽", y="Раздел", orientation="h", hover_data=["Статус"]))
    with st.expander("Исходные суммы и статусы"):
        table(sections)
    st.button("Перейти к структурному сигналу выбранного раздела", on_click=go_to, args=(PAGES[2],), type="primary")


def lineage(db, row):
    for title, section, version in lineage_keys(row):
        st.markdown("**" + title + "**")
        if version is None:
            st.info("Нет идентификатора версии источника.")
            continue
        key = (row["run_id"], row["region_id"], row["year"])
        rows = (db.read(q.POPULATION_LINEAGE, *key, version) if section is None
                else db.read(q.BUDGET_LINEAGE, *key, section, version))
        if len(rows) != 1:
            raise ContractError("Неоднозначное или отсутствующее происхождение для версии ODS " + str(version))
        table(rows)


def detail(db, target, run, show_peers=True):
    label, unit = METRICS[target["metric_code"]]
    st.subheader(target["section_name"])
    st.caption(f"{target['region_name']} · {target['year']} · {label} · {run['model_code']} · analysis_run_id={target['analysis_run_id']} · observation_id={target['observation_id']}")
    a, b, c, d = st.columns(4)
    a.metric("Факт", compact(target["metric_value"], unit))
    b.metric("Эталон", compact(target["baseline_value"], unit))
    c.metric("Отклонение, % от эталона", fmt(target["relative_delta_pct"]))
    d.metric("Аналоги", f"{target['baseline_count']} / 5")
    st.caption("Точные значения: факт — " + fmt(target["metric_value"]) + " " + unit + "; эталон — " + fmt(target["baseline_value"]) + " " + unit)
    st.markdown(f"**{direction(target)}** · {status_label(target['metric_status'])}")
    if target["reason"] or target["signal_reason"]:
        st.info(" / ".join(str(v) for v in (target["reason"], target["signal_reason"]) if v))
    if target["metric_value"] is not None and target["baseline_value"] is not None:
        chart(go.Figure(go.Bar(x=["Факт", "Медианный эталон"],
                               y=[float(target["metric_value"]), float(target["baseline_value"])],
                               marker_color=["#245A81", "#94A3B8"])).update_yaxes(title=unit))
    st.caption("Абсолютная разница: " + fmt(target["absolute_delta"]) + (" п.п." if target["metric_code"] in ("share", "plan_execution") else " " + unit)
               + " · Робастная оценка (диагностика): " + fmt(target["robust_score"])
               + " · Денежное отклонение, ₽ (не экономия): " + fmt(target["money_impact_rub"]))
    with st.expander("Территориальная сопоставимость и параметры запуска"):
        table(db.read(q.SCOPE, target["run_id"], target["region_id"], target["year"]))
        st.json(run["params"])
        st.code(f"run_id={run['run_id']} model_id={run['model_id']} analysis_run_id={run['analysis_run_id']}\nmethod={run['method_version']}\ncode_commit={run['code_commit']}\nparams_sha256={run['params_sha256']}")
    if not show_peers:
        st.button("Открыть фактические аналоги", on_click=go_to, args=(PAGES[1],), type="primary")
        return
    st.subheader("Сопоставимые регионы")
    peers = db.read(q.PEERS, target["observation_id"], target["analysis_run_id"])
    validate_peers(target, peers)
    st.caption("Ранг и расстояния сохранены при расчёте: в выбранной модели и в общем пространстве NC.")
    if target["decision"] not in ("signal", "no_signal"):
        st.warning("Список может быть неполным и диагностическим; это не полноценный эталон.")
    table(peers)
    st.subheader("Происхождение данных — до версии ODS и исходной строки CSV")
    options = {target["observation_id"]: target}
    options.update({p["reference_observation_id"]: p for p in peers})
    chosen = st.selectbox("Наблюдение для трассировки", list(options),
                          format_func=lambda k: f"{'Цель' if k == target['observation_id'] else 'Аналог'} · {options[k]['region_name']} · {k}",
                          key=f"lineage_{target['observation_id']}")
    lineage(db, options[chosen])
    st.caption("Пакет и строка наблюдения относятся к принятой загрузке; исходный пакет и строка — к первому появлению версии. SHA-256 относится к пакету наблюдения.")


def temporal(db, run, region, section, metric):
    st.header("Временные паттерны")
    rows = db.read(q.TEMPORAL, run["analysis_run_id"], region, section, metric)
    if len(rows) != 4 or {r["year"] for r in rows} != {2021, 2022, 2023, 2024}:
        raise ContractError("Неполный временной ряд.")
    st.caption("Эталон — предыдущий год. За 2021 год предыдущего наблюдения нет. Номинальные суммы не скорректированы на инфляцию.")
    label, unit = METRICS[metric]
    data = [{"Год": str(r["year"]), "Факт": r["metric_value"], "Эталон": r["baseline_value"]} for r in rows]
    chart(px.line(pd.DataFrame(data), x="Год", y=["Факт", "Эталон"], markers=True, labels={"value": unit, "variable": "Ряд"}))
    table(rows)


def robustness(db, runs, metric):
    st.header("Устойчивость результатов")
    kind = st.radio("Тип сигнала", ["structural", "temporal"], format_func=lambda x: {"structural":"Структурный","temporal":"Временной"}[x], horizontal=True)
    rows = db.read(q.SENSITIVITY, runs["NC"]["analysis_run_id"], metric, kind)
    if len(rows) != 20:
        raise ContractError("Ожидалось 20 аналитических сценариев.")
    primary = {r["analysis_run_id"] for r in runs.values()}
    data = [{"Сценарий": str(r["analysis_run_id"]), "Модель": r["model_code"],
             "Тип": "Основной" if r["analysis_run_id"] in primary else "Дополнительный",
             "Доля сигналов, %": 100 * (r["above"] + r["below"]) / r["evaluable"] if r["evaluable"] else None} for r in rows]
    chart(px.bar(data, x="Сценарий", y="Доля сигналов, %", color="Модель", facet_row="Тип"))
    st.caption("Доля среди оцениваемых наблюдений. Сценарии не суммируются; сравнение числа сигналов не измеряет их совпадение.")
    table(rows)
    pairs = db.read(q.COMPARE, runs["NC"]["analysis_run_id"], runs["NCF"]["analysis_run_id"], metric, kind)
    if len(pairs) != 4760 or len({(r["region_id"],r["year"],r["section_code"]) for r in pairs}) != 4760:
        raise ContractError("Неполное сопоставление моделей.")
    stats = directional_agreement(pairs)
    a,b,c = st.columns(3)
    a.metric("Направленный коэффициент Жаккара", fmt(stats["jaccard"], 3))
    b.metric("Совместно оцениваются", f"{stats['joint']} / {len(pairs)}")
    c.metric("Противоположные направления", str(stats["opposite"]))
    labels = {"same": "Одинаковое направление", "opposite": "Противоположное направление",
              "nc_only": "Только NC", "ncf_only": "Только NCF", "neither": "Нет сигнала в обеих моделях"}
    table([{"Категория": label, "Число": stats[key]} for key, label in labels.items()])
    st.caption(f"Объединение сигналов: {stats['union']}. Совпадение направления делится на объединение "
               "сигналов только среди совместно оцениваемых наблюдений. При пустом объединении коэффициент не определён.")
    if kind == "temporal":
        st.caption("Совпадение временных результатов следует из устройства метода и не является независимой валидацией.")


def profiles(db, run):
    st.subheader("Профили кластеров")
    rows = db.read(q.PROFILES, run["model_id"])
    if rows:
        data = [{"Кластер": str(r["cluster_no"]), "Признак": str(r["indicator_id"]),
                 "Среднее стандартизованное значение": float(r["mean_standardized"])} for r in rows if r["mean_standardized"] is not None]
        if data:
            chart(px.bar(data, x="Признак", y="Среднее стандартизованное значение", color="Кластер", barmode="group"))
    table(rows)
    st.caption("Стандартизованные значения безразмерны; коды признаков соответствуют справочнику DDS.")


def run_app(db):
    runs = db.runs()
    regions = db.read(q.REGIONS)
    labels = {r["region_id"]: r["region_name"] for r in regions}
    st.sidebar.radio("Страница", PAGES, key="page")
    model = st.sidebar.selectbox("Основной сценарий", ["NC", "NCF"], key="model")
    run = runs[model]
    year = st.sidebar.selectbox("Год", [2024, 2023, 2022, 2021], key="year")
    region = st.sidebar.selectbox("Регион", list(labels), format_func=labels.get, key="region")
    metric = st.sidebar.selectbox("Метрика сигнала", list(METRICS), format_func=lambda k: METRICS[k][0], key="metric")
    st.sidebar.caption(f"DDS #{run['run_id']} · DMT #{run['analysis_run_id']} · k=5 · q=0,9 · порог 15%")
    st.title("Бюджетные потоки")
    st.caption("Исследовательские сигналы отклонений не доказывают нарушения или неэффективность.")
    sections = db.read(q.SECTIONS, run["run_id"], year, region)
    if len(sections) != 14:
        raise ContractError("Ожидалось 14 функциональных разделов.")
    section_labels = {s["section_code"]: s["section_name"] for s in sections}
    section = st.sidebar.selectbox("Раздел", list(section_labels), format_func=section_labels.get, key="section")
    st.sidebar.caption("Выбранные регион, год, раздел и метрика сохраняются при переходе.")
    if st.session_state.page == PAGES[0]:
        overview(db, run, year, region, sections)
        return
    if st.session_state.page == PAGES[3]:
        temporal(db, run, region, section, metric)
        return
    if st.session_state.page == PAGES[4]:
        robustness(db, runs, metric)
        return
    signals = db.read(q.SIGNALS, run["analysis_run_id"], year, region, metric)
    if len(signals) != 14 or len({s["section_code"] for s in signals}) != 14:
        raise ContractError("Неполный или дублированный срез структурных наблюдений.")
    target = next(s for s in signals if s["section_code"] == section)
    st.header(st.session_state.page)
    if st.session_state.page == PAGES[2]:
        st.subheader("Отклонения по разделам")
        display = [{"Раздел": s["section_name"], "Отклонение, %": None if s["relative_delta_pct"] is None else float(s["relative_delta_pct"]),
                    "Решение": direction(s), "Статус": status_label(s["metric_status"])} for s in signals]
        chart(px.bar(display[::-1], x="Отклонение, %", y="Раздел", color="Решение",
                     orientation="h", color_discrete_map=COLORS, hover_data=["Статус"]).add_vline(x=0))
        table(display)
        with st.expander("Тепловая карта регионов"):
            rows = db.read(q.HEATMAP, run["analysis_run_id"], year, metric)
            if len(rows) != 1190:
                raise ContractError("Неполная матрица регионов.")
            frame = pd.DataFrame(rows)
            frame["relative_delta_pct"] = pd.to_numeric(frame["relative_delta_pct"], errors="coerce")
            frame.loc[~frame["decision"].isin(["signal","no_signal"]), "relative_delta_pct"] = float("nan")
            matrix = frame.pivot(index="region_name", columns="section_code", values="relative_delta_pct")
            chart(px.imshow(matrix, aspect="auto", color_continuous_scale="RdBu_r", color_continuous_midpoint=0, labels={"color":"Отклонение, %"}).update_layout(height=1100))
            st.caption("Пустая ячейка — не оценивается. Коды разделов раскрыты в таблице ниже.")
            table(rows)
    if st.session_state.page == PAGES[1]:
        profiles(db, run)
    detail(db, target, run, show_peers=st.session_state.page == PAGES[1])


def main():
    st.set_page_config(page_title="Бюджетные потоки", layout="wide")
    try:
        with snapshot() as db:
            run_app(db)
    except ContractError as exc:
        st.error(str(exc))
    except Exception:
        # Do not display a DSN, driver diagnostic or stack trace in the UI.
        st.error("Не удалось прочитать данные. Проверьте подключение, права и SQL-контракт по инструкции локального запуска.")
        st.stop()


if __name__ == "__main__":
    main()

