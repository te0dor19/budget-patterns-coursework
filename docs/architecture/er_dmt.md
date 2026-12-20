# ER: DMT (целевая спецификация)
Внешние узлы DDS — не новые физические таблицы DMT. VIEW не отображаются как сущности хранения.

```mermaid
erDiagram
    DDS_CLUSTERING_MODEL ||--o{ ANALYSIS_RUN : assigns
    DDS_DIM_UNIT ||--o{ DIM_METRIC : defines
    ANALYSIS_RUN ||--o{ METRIC_OBSERVATION : produces
    DIM_METRIC ||--o{ METRIC_OBSERVATION : measure
    DDS_DIM_REGION ||--o{ METRIC_OBSERVATION : territory
    DDS_DIM_PERIOD ||--o{ METRIC_OBSERVATION : period
    DDS_DIM_BUDGET_TYPE ||--o{ METRIC_OBSERVATION : budget
    DDS_DIM_BUDGET_SECTION ||--o{ METRIC_OBSERVATION : section
    METRIC_OBSERVATION ||--o{ SIGNAL_RESULT : tests
    SIGNAL_RESULT ||--o{ SIGNAL_REFERENCE_MEMBER : benchmark
    METRIC_OBSERVATION ||--o{ SIGNAL_REFERENCE_MEMBER : reference
    DIM_METRIC {
      smallint metric_id PK
      text metric_code
      text metric_version
      smallint unit_id FK
    }
    ANALYSIS_RUN {
      bigint analysis_run_id PK
      bigint model_id FK
      text method_version
      text code_commit
      jsonb params
      text params_sha256
    }
    METRIC_OBSERVATION {
      bigint observation_id PK
      bigint analysis_run_id FK
      text region_id FK
      smallint year FK
      smallint budget_type_id FK
      text section_code FK
      smallint metric_id FK
      numeric metric_value
      text metric_status
    }
    SIGNAL_RESULT {
      bigint observation_id PK,FK
      text signal_type PK
      numeric baseline_value
      integer baseline_count
      numeric relative_delta_pct
      text decision
    }
    SIGNAL_REFERENCE_MEMBER {
      bigint observation_id PK,FK
      text signal_type PK,FK
      bigint reference_observation_id PK,FK
    }
```

signal_result допускает максимум две проверки на observation (structural/temporal). Для temporal максимум один эталон; structural 0..N остальных регионов. Это дополнительные DQ/ограничения будущего DDL, не только FK. Detail факты DDS восстанавливаются по цепочке analysis_run→model→load_run и ключам наблюдения; это логический lineage, не FK к одному конкретному budget fact (может участвовать несколько фактов и знаменателей).
