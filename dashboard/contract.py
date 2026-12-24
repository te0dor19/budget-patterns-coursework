"""Presentation rules independent of the GUI or database driver."""
from decimal import Decimal

METRICS = {
    "nominal": ("Номинальные расходы", "₽"),
    "share": ("Доля расходов", "%"),
    "per_capita": ("Расходы на душу", "₽/чел."),
    "plan_execution": ("Исполнение плана", "%"),
    "real": ("Расходы в ценах 2021 (метод не утверждён)", "₽"),
}
DECISIONS = {
    "signal": "Сигнал",
    "no_signal": "Нет сигнала",
    "not_evaluable": "Не оценивается",
    "diagnostic": "Диагностика",
}


class ContractError(ValueError):
    pass


def validate_runs(rows, nc_id=3, ncf_id=4):
    """Fail closed: do not guess latest run or accept sensitivity parameters."""
    by_id = {r["analysis_run_id"]: r for r in rows}
    if nc_id == ncf_id or len(rows) != 2 or set(by_id) != {nc_id, ncf_id}:
        raise ContractError("Не найдены два заданных успешных primary-запуска.")
    nc, ncf = by_id[nc_id], by_id[ncf_id]
    for row, code in ((nc, "NC"), (ncf, "NCF")):
        p = row["params"]
        if (row["model_code"] != code or row["method_version"] != "two-level-v1"
            or row["feature_spec_version"] != "approved-two-level-v1"
            or row["base_year"] != 2021 or row["algorithm"] != "K-means" or p.get("k") != 5
            or p.get("radius_quantile") != .9 or p.get("threshold_pct") != 15
            or p.get("reference_model_id") != nc["model_id"]
            or p.get("baseline") != "median" or p.get("base_year") != 2021
            or not isinstance(p.get("radius"), (int, float, Decimal)) or p["radius"] <= 0):
            raise ContractError("Параметры не соответствуют primary NC/NCF.")
    for key in ("run_id", "code_commit", "model_commit", "environment_sha256", "params", "params_sha256"):
        if nc[key] != ncf[key]:
            raise ContractError("Primary-запуски не образуют сопоставимую пару: " + key)
    if nc["model_id"] == ncf["model_id"]:
        raise ContractError("Ожидаются две разные модели.")
    return {"NC": nc, "NCF": ncf}


def fmt(value, decimals=2):
    return "—" if value is None else f"{value:,.{decimals}f}".replace(",", " ").replace(".", ",")


def direction(row):
    if row["decision"] != "signal":
        return DECISIONS[row["decision"]]
    delta = row["relative_delta_pct"]
    if delta is None or delta == 0:
        raise ContractError("Некорректное направление сигнала.")
    return "Выше эталона" if delta > 0 else "Ниже эталона"


def summarize_totals(rows):
    """SUM only reported TOTAL values; always expose coverage. No zero imputation."""
    keys = {(r["region_id"], r["year"]) for r in rows}
    if len(keys) != len(rows):
        raise ContractError("Дубли в гранулярности TOTAL.")
    reported = [r["executed_rub"] for r in rows if r["executed_rub"] is not None]
    return (sum(reported, Decimal(0)) if reported else None, len(reported), len(rows))


def validate_peers(target, peers):
    if len(peers) != target["baseline_count"]:
        raise ContractError("Число фактических аналогов не совпадает с DMT.")
    if target["decision"] in ("signal", "no_signal") and len(peers) != 5:
        raise ContractError("Оцениваемый результат должен иметь пять аналогов.")
    if len({p["region_id"] for p in peers}) != len(peers):
        raise ContractError("Повтор региона в аналогах.")
    for i, p in enumerate(peers, 1):
        if (p["peer_rank"] != i or p["region_id"] == target["region_id"]
            or p["metric_status"] != "computed" or p["metric_value"] is None
            or any(p[k] != target[k] for k in ("analysis_run_id", "run_id", "year", "section_code", "metric_code"))):
            raise ContractError("Нарушена гранулярность или ранг аналога.")


def lineage_keys(row):
    """Only inputs actually required by the requested metric (expense always)."""
    yield "Расходы раздела", row["section_code"], row["expense_ods_version_id"]
    if row["metric_code"] == "share":
        yield "TOTAL (знаменатель)", "TOTAL", row["total_ods_version_id"]
    if row["metric_code"] == "per_capita":
        yield "Население (знаменатель)", None, row["population_ods_version_id"]



def directional_agreement(pairs):
    """Compare stored decisions only on the jointly evaluable domain."""
    counts = dict(joint=0, same=0, opposite=0, nc_only=0, ncf_only=0, neither=0)
    for row in pairs:
        a, b = row["nc_decision"], row["ncf_decision"]
        if a not in DECISIONS or b not in DECISIONS:
            raise ContractError("Неизвестное решение модели.")
        for decision, delta in ((a, row["nc_delta"]), (b, row["ncf_delta"])):
            if decision == "signal" and (delta is None or delta == 0):
                raise ContractError("Некорректное направление сигнала.")
        if a not in ("signal", "no_signal") or b not in ("signal", "no_signal"):
            continue
        counts["joint"] += 1
        if a == b == "signal":
            key = "same" if (row["nc_delta"] > 0) == (row["ncf_delta"] > 0) else "opposite"
        elif a == "signal":
            key = "nc_only"
        elif b == "signal":
            key = "ncf_only"
        else:
            key = "neither"
        counts[key] += 1
    counts["union"] = counts["joint"] - counts["neither"]
    counts["jaccard"] = counts["same"] / counts["union"] if counts["union"] else None
    return counts
