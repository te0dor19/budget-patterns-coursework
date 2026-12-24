# Локальный запуск аналитического дашборда

Требуется уже принятая PostgreSQL 18, БД budget_patterns, Python 3.11/3.12. Код не создаёт/не обновляет DWH. Сначала получить ветку `feat/dashboard-vertical-slice`; если PR #12 ещё открыт, эта ветка уже содержит его спецификацию.

## 1. Доступ только для чтения

Под администратором в pgAdmin, БД budget_patterns, создать **новую** роль (если имя занято, не переиспользовать роль без аудита):

```sql
CREATE ROLE budget_dashboard LOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
```

Установить уникальный пароль через pgAdmin (Role Properties → Definition), не включать пароль в SQL-файлы/коммиты. Затем выполнить `sql/bi_read/01_grant_reader.sql` под владельцем объектов. Только SELECT на перечисленных таблицах/представлениях, USAGE на DDS/DMT, CONNECT; STAGE/ODS не выдаются. Проверить отсутствие у роли членства в иных ролях и наследуемых PUBLIC прав CREATE/записи/SELECT сырого STAGE/ODS; если такие права есть, остановиться и согласовать безопасную конфигурацию, не менять принятые схемы самостоятельно. Проверка приложения без использования superuser.

## 2. Python (PowerShell, корень репозитория)

```powershell
git fetch origin
git switch --track origin/feat/dashboard-vertical-slice
cd dashboard
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
$env:BI_DATABASE_URL = 'host=127.0.0.1 port=5432 dbname=budget_patterns user=budget_dashboard'
```

Пароль передать через защищённый pgpass (`%APPDATA%\postgresql\pgpass.conf`, строка host:port:database:user:password; не коммитить), либо временный `PGPASSWORD` в локальной оболочке; не отправлять в чат. На Linux/macOS — python3, source .venv/bin/activate, export BI_DATABASE_URL, ~/.pgpass с правами 0600. Переменная DSN не логируется приложением. При другой принятой установке допустимо явное задание BI_NC_RUN и BI_NCF_RUN после сверки параметров и fingerprint; нет выбора latest или sensitivity.

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s tests -v
.\.venv\Scripts\python.exe check_local.py
.\.venv\Scripts\python.exe -m streamlit run app.py
```

Открыть http://127.0.0.1:8501. Сервер привязан к loopback, телеметрия отключена, графики без внешней карты/tiles. Не публиковать наружу; интернет нужен для установки зависимостей, не для чтения локального DWH. Версии прямых зависимостей фиксированы; полный transitives lock пока не сформирован. 

## 3. Приёмка (ожидается)

- check_local.py: обе модели, по 23800 structural observations, 7625/7536 signals; TOTAL 340, 85 в каждом году; share signal, пять реальных аналогов, точный expense и TOTAL lineage цели/каждого аналога; R033 blocked, real NULL, transaction read_only on.
- Дополнительно под BI ролью проверить SELECT effective privileges через pgAdmin: только требуемые данные; никаких INSERT/UPDATE/DELETE/TRUNCATE/CREATE на STAGE/ODS/DDS/DMT. Не выполнять пробные записи на принятой БД.
- UI: выбрать 2023, регион с найденным сигналом, раздел, share, NC; обзор → структурный сигнал → аналоги → lineage. Сверить факт, baseline, direction, ranks, версии с DMT; сменить NC→NCF, год/регион/метрику, проверить отсутствие старого контекста. Повторить для R033, real, per_capita 2024, partial peers/no_signal, нулевых и отсутствующих данных.
- Проверить отсутствие карты/фиктивных результатов; проверить все пять страниц.
- Выполнить 10 последовательных фильтраций и записать времена (целевые p95 ≤3 сек обычный срез, ≤8 сек detail; не измерены). Если SQL таймаут, сохранить запрос, EXPLAIN (без пересчёта) и ошибку. Не добавлять индексы в принятые слои без согласования.
- Прислать вывод check_local.py и скриншоты маршрута; не присылать DSN/пароли. Только после PASS можно считать этот вертикальный срез локально принятым. Численные протоколы DWH ранее приняты независимо.

[SQL-контракт, объём и статус](../docs/dashboard/IMPLEMENTATION_SLICE.md).

## 4. Повторная комплексная приёмка

Для существующей роли повторно выполнить обновлённый `sql/bi_read/01_grant_reader.sql` под владельцем объектов (не создавать роль заново). Из dashboard с настроенным подключением выполнить:

```powershell
.\.venv\Scripts\python.exe acceptance.py
```

Результаты сохраняются в `acceptance_artifacts/<UTC timestamp>/`: Markdown, JSON, безопасный сокращённый журнал, CSV замеров SQL. Ненулевой exit code означает FAIL. Автоматический PASS не заменяет визуальную приёмку, полный аудит безопасности или измерение задержки браузера. Не коммитить артефакты до проверки. Новые страницы ожидают локальной проверки.


### Повторный прогон после исправления от 24.12.2026

Первый комплексный прогон (8951e7a) показал PASS для синтаксиса, модульных тестов,
сквозного SQL-сценария и проверок прав, профилей, тепловых карт и временных рядов.
Запрос сравнения моделей достиг statement_timeout (10 с); последующие проверки
в той же транзакции были заблокированы. Тест интерфейса также завершился FAIL.
Новый запрос работает по ключам двух базовых таблиц DMT без двойного раскрытия
lineage-представления; тайм-аут не повышался. Каждая SQL-проверка изолирована
savepoint, а страницы проверяются отдельно. Добавлена проверка принятых
совокупных чисел направленного совпадения (все пять метрик) из
docs/FINAL_ANALYTICAL_ACCEPTANCE.md. Нулевое объединение не означает Жаккар = 0.
Права и данные не менялись: повторно выполнять GRANT не требуется, если предыдущий
скрипт выдачи прав уже выполнен. Повторная локальная приёмка обязательна.
