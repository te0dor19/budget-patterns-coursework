# Data lineage, загрузка и BPMN

```mermaid
flowchart TD
    Start([Новая пара источников]) --> Split{AND split}
    Split --> A[Казначейство: архив → готовый CSV]
    Split --> B[Росстат: подготовленный CSV]
    A --> SA[Python COPY STAGE treasury]
    B --> SB[Python COPY STAGE rosstat]
    SA --> QA{STAGE DQ}
    SB --> QB{STAGE DQ}
    QA -->|FAIL| EA[Исправление и повтор ветви]
    QB -->|FAIL| EB[Исправление и повтор ветви]
    EA --> SA
    EB --> SB
    QA -->|PASS| OA[ODS apply_pending treasury]
    QB -->|PASS| OB[ODS apply_pending rosstat]
    OA --> VA{Проверка ветви}
    OB --> VB{Проверка ветви}
    VA -->|FAIL| EA2[Диагностика ODS]
    VB -->|FAIL| EB2[Диагностика ODS]
    EA2 --> OA
    EB2 --> OB
    VA -->|PASS| Join{AND join}
    VB -->|PASS| Join
    Join --> C[Полный ODS DQ и выбор пары пакетов]
    C -->|FAIL| Halt[Пауза и исправление]
    C -->|PASS| D[DDS: immutable run + факты + scope]
    D -->|PASS| E[Python: модель и признаки]
    E -->|PASS| F[DMT: анализ + результаты]
    F -->|PASS| G([Витрины и отчёт])
    D -->|FAIL| Halt
    E -->|FAIL| Halt
    F -->|FAIL| Halt
```

Mermaid — эскиз потока для будущей BPMN, не BPMN-файл. Два AND, не exclusive gateway: оба токена нужны. Ошибка не создает успешный токен. `ods.apply_pending('treasury')` и `ods.apply_pending('rosstat')` логически отдельны, общий advisory lock сериализует запись; physical parallel execution не обещается. Текущий общий ODS DQ содержит no_pending_success и обе ветви, поэтому запускать full DQ **после** join; до join используются source-specific критерии (будущие read-only запросы, не меняется текущий SQL). SKIPPED допустим как успешная ветвь только если существует ранее принятый пакет той же версии/хеша. После join явно фиксировать выбранную пару batch_id; простое «последние актуальные версии» не обеспечивает воспроизводимость.

## Трассировка назад
| от | к | способ |
|---|---|---|
| signal_result | metric_observation, signal_reference_member | PK/FK и точный состав benchmark |
| metric_observation | DDS load_run, budget facts/indicator facts | через analysis_run→model→load_run; ключ run/region/year/budget/section и metric definition определяет все входные строки, включая TOTAL, population или цепочку CPI |
| region_cluster | model→run, features+feature_values | PK/FK, base_year, indicator_id, фиксированный входной вектор, масштабирование и конфиг |
| DDS fact | ODS version_id + selected batch | FK к hist; run batch → соответствующая lineage row; сверить бизнес-ключи и значения; wide field→indicator source_field |
| ODS hist | origin raw | composite FK (origin_batch_id,origin_csv_row_number); дополнительные raw observation links из lineage для unchanged |
| ODS lineage | STAGE | composite FK(raw batch_id,csv_row_number), FK processed batch |
| STAGE treasury | исходный XLS | CSV row, batch hash, архив, вложенный архив, файл, лист, номер строки, номера колонок, source_sha256; отсутствующая строка заслуживает NULL source_row |
| STAGE rosstat | готовый CSV | batch hash, source_file, csv_row_number; первичный лист только каталожная методология, нет гарантированного row-level provenance в текущем CSV |

Путь новой полной версии источника: новый stage batch→DQ→apply_pending; факты изменяются только при NULL-safe сравнении, старые версии сохраняются. DDS новый immutable snapshot только при новой паре/контракте; DMT новый запуск при новой модели/параметрах. Контрольный запрос восстановления старого запуска после нового пакета должен выдавать прежние версии, значения, состав benchmark и решение. Не надо возвращать текущие значения под историческим run_id.

## Минимальные DQ барьеры
- STAGE: source hash, complete snapshot, PK, source date, cents/TOTAL, статусы и pass. ODS: exact mapped coverage, no pending accepted, SCD2, lineage, повтор; ошибку откатывать.
- DDS: success sources, exact lineage per source batch, 85×4 coverage, 5100/4760/340, сохранение NULL и валидация единиц; scope coded; 680 сверок; FK и бизнес-ключи; idempotent run (fingerprint/value). Срез нельзя менять после success.
- Model: все 85 assignment statuses; отсутствующие признаки/исключения объяснены, не присвоены молча; размер группы, stability, отсутствие расходов среди признаков; 1 model → 1 DDS run; состав векторов и центров.
- DMT: metric grid и пороги versioned; no divide-by-zero; unknown scope/missing → abstention; самоисключение из эталона; min peers; temporal year−1, не previous SCD2; не суммировать TOTAL; сохранение полного lineage. Повтор того же запуска SKIPPED, новый порог создает новую версию. Тест восстановления прежнего результата после исправления данных.
