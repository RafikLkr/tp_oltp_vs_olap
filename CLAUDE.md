# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

A hands-on lab (TP) comparing PostgreSQL (OLTP) vs ClickHouse (OLAP) performance on 50 million rows of
synthetic retail sales data (250 stores, 2020-2025). Everything runs via Docker Compose; there is no
application code, build step, or test suite — the deliverable is benchmark numbers filled into the
results table in `README.md`.

## Commands

```bash
# Setup
cp .env.example .env
mkdir -p data
docker compose up -d
docker compose ps                              # expect tp_postgres and tp_clickhouse Up

# 1. Populate PostgreSQL (15-45 min: generates 50M rows in 5 batches of 10M, then indexes + ANALYZE)
docker exec -i tp_postgres psql -U admin -d retail < sql/01_postgres_init.sql
docker exec tp_postgres psql -U admin -d retail -c "SELECT COUNT(*) FROM sales;"

# 2. Create the ClickHouse table
docker exec -i tp_clickhouse clickhouse-client --user admin --password admin123 --multiquery < sql/02_clickhouse_init.sql

# 3. Move data PostgreSQL -> ClickHouse via CSV (data/ is bind-mounted into both containers)
bash scripts/export_postgres_csv.sh          # writes ./data/sales.csv (~6-8 GB)
bash scripts/import_clickhouse_csv.sh
bash scripts/check_counts.sh                 # confirms both sides have 50,000,000 rows

# 4. Analytical benchmarks (run each query 3x: note cold-cache first run separately, then median of the rest)
docker exec -it tp_postgres psql -U admin -d retail            # then \timing on, paste queries from sql/03_queries_postgres.sql
docker exec -i tp_clickhouse clickhouse-client --user admin --password admin123 --database retail --multiquery < sql/04_queries_clickhouse.sql

# 5. Row-update benchmark (10,000 random single-row UPDATEs, seeded for reproducibility)
pip install psycopg2-binary clickhouse-driver
python scripts/bench_updates.py postgres
python scripts/bench_updates.py clickhouse

# Teardown / reset
docker compose down          # stop
docker compose down -v       # stop and wipe volumes (full reset, re-run from step 1)
```

## Architecture

**Pipeline, not an app.** The repo is a linear sequence of SQL scripts + shell scripts that generate,
transfer, and query the same dataset in two engines with deliberately different storage models:

- `sql/01_postgres_init.sql` — creates `sales` (row-store) and generates all 50M rows via `generate_series`
  batches *before* indexing (indexes/ANALYZE run only after the bulk insert, for speed).
- `sql/02_clickhouse_init.sql` — creates `retail.sales` as `MergeTree`, `PARTITION BY toYYYYMM(sale_date)`,
  `ORDER BY (store_id, sale_id)`. The partition and sort-key choices are deliberate: monthly partitioning
  lets ClickHouse skip whole partitions on date-filtered queries, and sorting by `(store_id, sale_id)`
  matches the window function and per-store aggregation in the benchmark queries.
- `scripts/export_postgres_csv.sh` / `scripts/import_clickhouse_csv.sh` — the only data transfer path is
  CSV through the shared `./data` bind mount (`data/` is gitignored — multi-GB, never commit it). There is
  no direct PG→CH connector.
- `sql/03_queries_postgres.sql` / `sql/04_queries_clickhouse.sql` — the same four benchmark queries
  (A: sliding-window average, B: revenue by store/year/month, C: top-20 products, D: average basket per
  customer) written twice, once per SQL dialect, so timings are comparable. Query A's window function
  *must* be computed over the full unfiltered dataset (CTE) before applying `WHERE sale_id > 49900000` —
  filtering first would shrink the window's lookback set and invalidate the comparison.
- `scripts/bench_updates.py` — single script, dispatches on a `postgres|clickhouse` CLI arg. This is where
  the two engines diverge most: ClickHouse has no true row UPDATE — `ALTER TABLE UPDATE` is an async
  mutation, and the script forces `mutations_sync=1` so timings are honest (this makes ClickHouse look much
  slower here, which is the intended takeaway, not a misconfiguration).

**Sales revenue formula**, used identically everywhere: `quantity * unit_price - discount`.

Container/DB credentials all default to `admin`/`admin123` via `.env` (see `.env.example`); scripts read
`POSTGRES_USER`, `CLICKHOUSE_USER`, `CLICKHOUSE_PASSWORD` from the environment with those same fallbacks
hardcoded, so `.env` only needs edits if you want different credentials.
