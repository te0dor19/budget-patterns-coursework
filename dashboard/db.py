"""One read-only repeatable-read snapshot per UI execution; no global data cache."""
from contextlib import contextmanager
import os
import queries
from contract import ContractError, validate_runs


class Reader:
    def __init__(self, conn):
        self.conn = conn

    def read(self, sql, *params):
        if sql not in queries.ALLOWLIST:
            raise ContractError("Запрос вне read-only контракта.")
        with self.conn.cursor() as cur:
            cur.execute(sql, params)
            return cur.fetchall()

    def runs(self):
        ids = int(os.getenv("BI_NC_RUN", "3")), int(os.getenv("BI_NCF_RUN", "4"))
        return validate_runs(self.read(queries.RUNS, *ids), *ids)


@contextmanager
def snapshot():
    import psycopg
    from psycopg.rows import dict_row
    dsn = os.getenv("BI_DATABASE_URL")
    if not dsn:
        raise ContractError("Установите BI_DATABASE_URL согласно инструкции запуска.")
    with psycopg.connect(dsn, row_factory=dict_row, connect_timeout=5,
                         application_name="budget_dashboard",
                         options="-c statement_timeout=10000 -c lock_timeout=3000") as conn:
        conn.read_only = True
        conn.isolation_level = psycopg.IsolationLevel.REPEATABLE_READ
        yield Reader(conn)
