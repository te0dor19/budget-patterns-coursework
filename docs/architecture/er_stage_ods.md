# ER: STAGE + ODS (реальный DDL PR #5)
Показаны ключи и основные атрибуты, полный словарь в [as_is.md](as_is.md). Mermaid не показывает составной UK как отдельный объект; FK raw↔lineage и origin используют (batch_id,csv_row_number). Кратности показывают физические ограничения (не ожидаемые 85×4).

```mermaid
erDiagram
    STAGE_LOAD_BATCH ||--o{ STAGE_TREASURY_RAW : loads
    STAGE_LOAD_BATCH ||--o{ STAGE_ROSSTAT_RAW : loads
    STAGE_LOAD_BATCH ||--o| ODS_PROCESSED_BATCH : processed
    ODS_REGION ||--o{ ODS_REGION_SOURCE_MAP : aliases
    ODS_REGION ||--o{ ODS_BUDGET_EXPENSE_HIST : history
    ODS_REGION ||--o{ ODS_REGIONAL_INDICATOR_HIST : history
    STAGE_TREASURY_RAW ||--o{ ODS_BUDGET_EXPENSE_HIST : origin
    STAGE_ROSSTAT_RAW ||--o{ ODS_REGIONAL_INDICATOR_HIST : origin
    STAGE_TREASURY_RAW ||--o| ODS_TREASURY_LINEAGE : observed
    STAGE_ROSSTAT_RAW ||--o| ODS_ROSSTAT_LINEAGE : observed
    ODS_PROCESSED_BATCH ||--o{ ODS_TREASURY_LINEAGE : processes
    ODS_PROCESSED_BATCH ||--o{ ODS_ROSSTAT_LINEAGE : processes
    ODS_BUDGET_EXPENSE_HIST ||--o{ ODS_TREASURY_LINEAGE : references
    ODS_REGIONAL_INDICATOR_HIST ||--o{ ODS_ROSSTAT_LINEAGE : references
    STAGE_LOAD_BATCH {
      bigint batch_id PK
      text source_system
      text file_sha256
      text status
      bigint rows_loaded
    }
    STAGE_TREASURY_RAW {
      bigint batch_id PK,FK
      smallint year PK
      text treasury_code PK
      text section_code PK
      integer csv_row_number
      numeric executed_rub
      numeric approved_rub
    }
    STAGE_ROSSTAT_RAW {
      bigint batch_id PK,FK
      text region PK
      smallint year PK
      integer csv_row_number
    }
    ODS_REGION {
      text region_id PK
      text region_name UK
      text federal_district
      text territory_scope
    }
    ODS_REGION_SOURCE_MAP {
      text source_system PK
      text source_key PK
      text region_id FK
      text audit_source_label
    }
    ODS_PROCESSED_BATCH {
      bigint batch_id PK,FK
      text source_system
      timestamptz processed_at
      bigint input_rows
    }
    ODS_BUDGET_EXPENSE_HIST {
      bigint version_id PK
      text region_id FK
      smallint year
      text section_code
      bigint origin_batch_id FK
      integer origin_csv_row_number FK
      timestamptz valid_from
      timestamptz valid_to
      boolean is_current
    }
    ODS_REGIONAL_INDICATOR_HIST {
      bigint version_id PK
      text region_id FK
      smallint year
      bigint origin_batch_id FK
      integer origin_csv_row_number FK
      timestamptz valid_from
      timestamptz valid_to
      boolean is_current
    }
    ODS_TREASURY_LINEAGE {
      bigint batch_id PK,FK
      integer csv_row_number PK,FK
      bigint version_id FK
    }
    ODS_ROSSTAT_LINEAGE {
      bigint batch_id PK,FK
      integer csv_row_number PK,FK
      bigint version_id FK
    }
```

region_source_map участвует в представлениях input, но не FK от raw. Внешние ключи к ODS processed не заменяют origin lineage. В схеме нет отдельной связи между двумя hist-таблицами.
