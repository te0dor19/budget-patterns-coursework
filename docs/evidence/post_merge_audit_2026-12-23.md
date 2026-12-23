# Аудит после последовательных merge PR #8–10 — 23.12.2026

Аудит GitHub (не повторный запуск PostgreSQL). Все три PR закрыты с merged=true, но цели отличаются от main.

| PR | Цель merge | Merge commit | В main на момент аудита |
|---|---|---|---|
| #8 | main | `fc03c8b58b6f68e259c6acd934f8dc5bba90e4ca` | да |
| #9 | feat/region-clustering-nc-ncf | `c8ebcc0021649317f5fc3cf84a2e6f09c242c8f7` | нет |
| #10 | feat/dmt-two-level-signals | `6e63853e8964ef07157ae7660a069deeba2e8a54` | нет |

main = `fc03c8b58b6f68e259c6acd934f8dc5bba90e4ca`. Финальная зависимая вершина = `6e63853e8964ef07157ae7660a069deeba2e8a54`. PR #4–7 merged в main, их merge commits — предки main; при сравнении последующих изменений не обнаружено модификаций/удалений ранее принятых SQL STAGE/ODS/DDS. GitHub compare main → финальная вершина: diverged (9 ahead, 2 behind), общий предок dabace2f3da8fa566acd047d1464a926a7ff6bc6. В main отсутствуют DMT pipeline, validation SQL и два итоговых протокола; в финальной зависимой вершине они присутствуют. Три обновленных документа кластеризации из main перенесены в интеграционную ветку точными blob SHA, чтобы сохранить полный комплект.

## Сверка принятых файлов
43/43 совпадения Git blob SHA, включая 22 SQL. Сравнивались PR #8 head с main и PR #9–10 head с финальной зависимой вершиной. Ни один SQL/Python не изменен.

| Путь | Принятый и проверенный SHA |
|---|---|
| `docs/evidence/approved/local_acceptance_2026-12-23.md` | `fe0a10058c7c2e5604f8f9b3e4c56ad068c6a583` |
| `sql/clustering/01_validate_models.sql` | `be920f2091db5b570b90deb243a6ddeba3422a17` |
| `sql/clustering/02_inspect_models.sql` | `542b3c32f13d3585e78953f22d6383f186f42a67` |
| `sql/clustering/03_fingerprints.sql` | `cdea20860fce630368221e2c20b0e41b7d9700e1` |
| `sql/clustering/04_validate_approved.sql` | `0c175ccf052d741475aa72013f8c3479023b1478` |
| `src/clustering/analyze_peers.py` | `d052df05137b79b1491632f0794c8d0630497f2e` |
| `src/clustering/compare_algorithms.py` | `ca831ad951cebd447e6d88f998a7261d5b6b6f33` |
| `src/clustering/fit_approved.py` | `38cb4772a2c1281698cd754d0ed10976b0637e95` |
| `src/clustering/fit_regions.py` | `8fb0c5dbdd8093eceb5bc19f8c42ba72fd4663f9` |
| `src/requirements-clustering-comparison.txt` | `1a4535d56d91ca24805b2dfaf2581ea58a5b7cdc` |
| `src/requirements-clustering.txt` | `f35a685b411e857c7bfe76ebd3109b02524b47da` |
| `tests/test_approved.py` | `7abffbd7ce2dadf8e0fc9eb138f0585017d3edea` |
| `tests/test_clustering.py` | `fb35912a3c293a7c7f7f2d3feba2335d3fa74c25` |
| `tests/test_comparison.py` | `405d665aaaba699824da410318995d0b119eefd6` |
| `docs/evidence/dmt_local_acceptance_2026-12-23.md` | `77065bc58bb4b5aa49438c879702d0789f0c46f3` |
| `docs/evidence/validation/final_numerical_acceptance_2026-12-23.md` | `d743d224adcef1e5f961391e69e5efcd45cba64c` |
| `docs/evidence/validation/local_execution_2026-12-23.md` | `4dbee276b7a32f1a933382c264e8fa74f00b5962` |
| `sql/dmt/01_install.sql` | `69898c5f10bbe53c48ffbc45fa6ffcf4da38f39b` |
| `sql/dmt/02_pipeline.sql` | `5ed60feaa5ecaf9f179022c30c0ab2ed67cf2d23` |
| `sql/dmt/03_views_dq.sql` | `83fde930a802c8a02ea8687c46da2362e6d5d32d` |
| `sql/dmt/04_run_primary.sql` | `ab82314aed7f6b75686226c11ddeb936503a6297` |
| `sql/dmt/05_sensitivity.sql` | `8713e69536c49f55286d5a2a07dadb9ff3095c59` |
| `sql/dmt/06_test_idempotency.sql` | `d6df60ac94c1428e1bb70614c2444ba382132413` |
| `sql/dmt/07_inspect.sql` | `f1d35fa1ee7bc8561c5e89418a09f61ae74d9d87` |
| `sql/dmt/08_diagnose_readonly.sql` | `13f4f933efca3b2acbf2764c43a33a8d998c8832` |
| `sql/dmt/09_export_primary.sql` | `2667e9e74a381412bfc913f3fffe10c74bb60148` |
| `sql/validation/01_validate_readonly.sql` | `39bc10540444ca5ae7a976335b36fb39d6e08382` |
| `sql/validation/02_diagnose_readonly.sql` | `d387fa9e26a7adc4fb630ec96e3ea6c05ba2dbe9` |
| `sql/validation/queries/01_directional_agreement.sql` | `481d101804ca97a580ecd4d29565c9085fb77681` |
| `sql/validation/queries/02_signal_rates.sql` | `cfe976ae1556baea19cc44bd0f304a0b6476d962` |
| `sql/validation/queries/03_persistence.sql` | `019b0869a0b6bf4523e00b11c1dcd08b656d8a4f` |
| `sql/validation/queries/04_peer_distances.sql` | `4213ca3634ab63f13164ce25fdd8d20a3ff7e7ba` |
| `sql/validation/queries/05_cluster_profiles.sql` | `dabd350bde289291fb6fb2757fab87b46b5b80b9` |
| `sql/validation/queries/06_silhouette.sql` | `2293cb49c2ef7aea4159e9a0add07d4a7021eee0` |
| `sql/validation/queries/07_sensitivity.sql` | `6367056577b8dffd07526c668bb35dfa3d17e93f` |
| `src/requirements-validation.txt` | `801f89a14aaa781362817963e69a065ae066aed6` |
| `src/validation/validate_signals.py` | `fe4e5046356fb636a0d71e65d8cfabbb8143b158` |
| `src/validation/verify_repeat.py` | `34ee2fe7f14f2c14254f67950df092b6956a7a45` |
| `tests/audit_actual.py` | `c470c1c55c901c58c73d9dbe148a8e3b43484df8` |
| `tests/compare_local_exports.py` | `80e9e5ca3f4bc824df0f305e103f7f89ef1f415a` |
| `tests/compare_primary_exports.py` | `d920cc2c98402ab8d6214da878aeede41ca5a409` |
| `tests/test_performance_equivalence.py` | `edd8d8dcb9de71923b52cd3c0b083a4717b04844` |
| `tests/test_validation_equivalence.py` | `3513ef19edb1cf060ee4243c11c63cfc4c2c6eeb` |

## Итог и действие
Локальная техническая и аналитическая приемка завершена по ранее оформленным протоколам. Git-интеграция еще ожидает завершающего PR в main. Подготовка ветки от финальной зависимой вершины сохраняет историю принятых коммитов и включает три недостающих документа PR #8. Предлагается обычный merge commit после отдельного согласия, затем проверить main. Новый fit, перепарсинг, расчет, изменение PostgreSQL и merge не выполнялись. Дальше — дизайн визуализации и оформление исследования.
