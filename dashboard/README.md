# Запуск аналитической панели

Панель работает с подготовленной базой PostgreSQL 18 и читает результаты DDS и DMT. Для запуска не требуется повторное обучение моделей или повторный расчёт сигналов. Нужны Python 3.11/3.12, установленные зависимости и роль базы данных с необходимыми правами чтения.

## Настройка базы

В базе budget_patterns администратор может создать отдельную роль:

```sql
CREATE ROLE budget_dashboard LOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
```

Задайте уникальный пароль средствами PostgreSQL или pgAdmin. Выполните `sql/bi_read/01_grant_reader.sql` под владельцем объектов. Повторно создавать существующую роль не нужно. Убедитесь, что права через членство в других ролях и PUBLIC не позволяют записывать данные или читать необработанные записи STAGE/ODS.

## Запуск в Windows

Из корня репозитория:

```powershell
cd dashboard
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
$env:BI_DATABASE_URL = 'host=127.0.0.1 port=5432 dbname=budget_patterns user=budget_dashboard'
```

Передайте пароль через pgpass или временную переменную PGPASSWORD локальной оболочки. Не записывайте пароль в репозиторий. На Linux и macOS используйте python3 и активируйте окружение командой `source .venv/bin/activate`.

```powershell
.\.venv\Scripts\python.exe -m streamlit run app.py
```

Откройте http://127.0.0.1:8501. Панель рассчитана на локальный запуск. При нестандартных идентификаторах основных аналитических запусков NC/NCF задайте BI_NC_RUN и BI_NCF_RUN после проверки параметров и контрольных отпечатков.

## Проверка

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s tests -v
.\.venv\Scripts\python.exe check_local.py
.\.venv\Scripts\python.exe acceptance.py
```

Последняя команда сохраняет отчёт Markdown, JSON, журнал и CSV замеров в папку acceptance_artifacts. Успешная автоматическая проверка не заменяет ручную проверку интерфейса, аудит всех прав и замеры отклика в браузере.

При демонстрации удобно начать с обзора расходов, выбрать регион и год, перейти к структурному отклонению и посмотреть фактическое значение, эталон и список аналогов. Затем можно открыть временной ряд и страницу устойчивости, чтобы сопоставить результаты NC и NCF. Отсутствие данных не означает нулевое отклонение, а сигнал не является доказательством неэффективности расходов.

[Исходный протокол локальной проверки](../docs/evidence/dashboard/local_acceptance_2026-12-24.md)
