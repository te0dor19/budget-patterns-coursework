# ER: DDS (целевая спецификация)

Разбито на две диаграммы для читаемости. Составные FK и UK см. [target_model.md](target_model.md); внешние ODS-узлы не входят в 17 таблиц DDS.

```mermaid
erDiagram
    ODS_REGION ||--o| DIM_REGION : identifies
    DIM_FEDERAL_DISTRICT ||--o{ DIM_REGION : contains
    ODS_PROCESSED_BATCH ||--o{ LOAD_RUN : treasury_snapshot
    ODS_PROCESSED_BATCH ||--o{ LOAD_RUN : rosstat_snapshot
    LOAD_RUN ||--o{ FACT_BUDGET_EXPENSE : snapshot
    LOAD_RUN ||--o{ FACT_REGIONAL_INDICATOR : snapshot
    LOAD_RUN ||--o{ REGION_PERIOD_SCOPE : evaluates
    DIM_REGION ||--o{ FACT_BUDGET_EXPENSE : territory
    DIM_REGION ||--o{ FACT_REGIONAL_INDICATOR : territory
    DIM_REGION ||--o{ REGION_PERIOD_SCOPE : territory
    DIM_PERIOD ||--o{ FACT_BUDGET_EXPENSE : period
    DIM_PERIOD ||--o{ FACT_REGIONAL_INDICATOR : period
    DIM_PERIOD ||--o{ REGION_PERIOD_SCOPE : period
    DIM_BUDGET_TYPE ||--o{ FACT_BUDGET_EXPENSE : budget
    DIM_BUDGET_SECTION ||--o{ FACT_BUDGET_EXPENSE : section
    DIM_BUDGET_SECTION o|--o{ DIM_BUDGET_SECTION : parent
    DIM_UNIT ||--o{ DIM_INDICATOR : target_unit
    DIM_UNIT ||--o{ DIM_INDICATOR : source_unit
    DIM_INDICATOR ||--o{ FACT_REGIONAL_INDICATOR : measure
    ODS_BUDGET_EXPENSE_HIST ||--o{ FACT_BUDGET_EXPENSE : version
    ODS_REGIONAL_INDICATOR_HIST ||--o{ FACT_REGIONAL_INDICATOR : version
    DIM_FEDERAL_DISTRICT {
      smallint district_id PK
      text district_name UK
    }
    DIM_REGION {
      text region_id PK,FK
      smallint district_id FK
      text region_name
      text territory_scope
    }
    DIM_PERIOD {
      smallint year PK
      date report_date
    }
    DIM_BUDGET_TYPE {
      smallint budget_type_id PK
      text budget_type_code UK
    }
    DIM_BUDGET_SECTION {
      text section_code PK
      text parent_section_code FK
      boolean is_total
    }
    DIM_UNIT {
      smallint unit_id PK
      text unit_code UK
    }
    DIM_INDICATOR {
      smallint indicator_id PK
      text indicator_code
      smallint unit_id FK
      smallint source_unit_id FK
      text method_version
    }
    LOAD_RUN {
      bigint run_id PK
      bigint treasury_batch_id FK
      bigint rosstat_batch_id FK
      text contract_version
      text scope_policy_version
    }
    FACT_BUDGET_EXPENSE {
      bigint run_id PK,FK
      text region_id PK,FK
      smallint year PK,FK
      smallint budget_type_id PK,FK
      text section_code PK,FK
      bigint ods_version_id FK
      numeric executed_rub
      numeric approved_rub
    }
    FACT_REGIONAL_INDICATOR {
      bigint run_id PK,FK
      text region_id PK,FK
      smallint year PK,FK
      smallint indicator_id PK,FK
      bigint ods_version_id FK
      numeric value
    }
    REGION_PERIOD_SCOPE {
      bigint run_id PK,FK
      text region_id PK,FK
      smallint year PK,FK
      text cross_source_status
      text structural_status
      text temporal_prev_status
    }
```

```mermaid
erDiagram
    LOAD_RUN ||--o{ CLUSTERING_MODEL : inputs
    DIM_PERIOD ||--o{ CLUSTERING_MODEL : base_year
    CLUSTERING_MODEL ||--o{ MODEL_FEATURE : defines
    DIM_INDICATOR ||--o{ MODEL_FEATURE : measure
    CLUSTERING_MODEL ||--o{ CLUSTER : defines
    CLUSTERING_MODEL ||--o{ REGION_CLUSTER : assigns
    DIM_REGION ||--o{ REGION_CLUSTER : member
    CLUSTER o|--o{ REGION_CLUSTER : membership
    REGION_CLUSTER ||--o{ MODEL_FEATURE_VALUE : vector
    MODEL_FEATURE ||--o{ MODEL_FEATURE_VALUE : coordinate
    CLUSTER ||--o{ CLUSTER_CENTROID : center
    MODEL_FEATURE ||--o{ CLUSTER_CENTROID : coordinate
    CLUSTERING_MODEL {
      bigint model_id PK
      bigint run_id FK
      smallint base_year FK
      text algorithm
      text model_config_sha256
    }
    MODEL_FEATURE {
      bigint model_id PK,FK
      smallint feature_no PK
      smallint indicator_id FK
      text transform_code
      numeric center
      numeric scale
    }
    CLUSTER {
      bigint model_id PK,FK
      smallint cluster_no PK
      text cluster_name
      text description
    }
    REGION_CLUSTER {
      bigint model_id PK,FK
      text region_id PK,FK
      smallint cluster_no FK
      text assignment_status
    }
    MODEL_FEATURE_VALUE {
      bigint model_id PK,FK
      text region_id PK,FK
      smallint feature_no PK,FK
      numeric standardized_value
    }
    CLUSTER_CENTROID {
      bigint model_id PK,FK
      smallint cluster_no PK,FK
      smallint feature_no PK,FK
      numeric centroid_value
    }
```

Неназначенный регион имеет assignment_status=excluded и NULL cluster_no. Внешний ключ на кластер составной (model_id,cluster_no). Вектор и центроид используют составные ключи, не разрешают связывать признаки и кластеры разных моделей.
