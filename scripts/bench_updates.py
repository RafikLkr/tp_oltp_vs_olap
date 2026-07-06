#!/usr/bin/env python3
"""
bench_updates.py
================
Benchmark de 10 000 mises à jour aléatoires sur la table sales.

Usage :
    python scripts/bench_updates.py postgres
    python scripts/bench_updates.py clickhouse

Prérequis (pip install) :
    pip install psycopg2-binary clickhouse-driver

Comportement :
    • Choisit un sale_id aléatoire entre 1 et 50 000 000
    • Choisit un delta parmi -1, 0, +1
    • Met à jour quantity en veillant à ne jamais descendre sous 1
    • Mesure le temps total et le temps moyen par update
"""

import sys
import time
import random
import statistics
from typing import Callable

# ─────────────────────────────────────────────────────────────
# Configuration
# ─────────────────────────────────────────────────────────────
NB_UPDATES    = 10_000
MAX_SALE_ID   = 50_000_000
DELTAS        = [-1, 0, 1]

# PostgreSQL
PG_HOST     = "localhost"
PG_PORT     = 5432
PG_USER     = "admin"
PG_PASSWORD = "admin123"
PG_DB       = "retail"

# ClickHouse
CH_HOST     = "localhost"
CH_PORT     = 9000
CH_USER     = "admin"
CH_PASSWORD = "admin123"
CH_DB       = "retail"


# ─────────────────────────────────────────────────────────────
# Benchmark PostgreSQL
# ─────────────────────────────────────────────────────────────
def run_postgres() -> None:
    try:
        import psycopg2
    except ImportError:
        print("❌ Module manquant : pip install psycopg2-binary")
        sys.exit(1)

    print("Connexion à PostgreSQL...")
    conn = psycopg2.connect(
        host=PG_HOST, port=PG_PORT,
        user=PG_USER, password=PG_PASSWORD,
        dbname=PG_DB
    )
    conn.autocommit = False
    cur = conn.cursor()
    print(f"✅ Connecté à PostgreSQL ({PG_HOST}:{PG_PORT}/{PG_DB})\n")

    durations: list[float] = []
    errors = 0

    print(f"Lancement de {NB_UPDATES} mises à jour aléatoires...")
    global_start = time.perf_counter()

    for i in range(NB_UPDATES):
        sale_id = random.randint(1, MAX_SALE_ID)
        delta   = random.choice(DELTAS)

        t0 = time.perf_counter()
        try:
            # GREATEST(1, quantity + delta) garantit quantity >= 1
            cur.execute(
                """
                UPDATE sales
                SET    quantity = GREATEST(1, quantity + %s)
                WHERE  sale_id  = %s
                """,
                (delta, sale_id)
            )
            conn.commit()
        except Exception as exc:
            conn.rollback()
            errors += 1
            if errors <= 5:      # n'affiche que les 5 premières erreurs
                print(f"  ⚠️  Erreur update #{i}: {exc}")
        t1 = time.perf_counter()

        durations.append(t1 - t0)

        # Progression tous les 1000 updates
        if (i + 1) % 1000 == 0:
            elapsed = time.perf_counter() - global_start
            print(f"  {i+1:>6}/{NB_UPDATES}  –  {elapsed:.1f}s écoulées")

    global_end = time.perf_counter()
    cur.close()
    conn.close()

    _print_results("PostgreSQL", durations, global_end - global_start, errors)


# ─────────────────────────────────────────────────────────────
# Benchmark ClickHouse
# ─────────────────────────────────────────────────────────────
def run_clickhouse() -> None:
    try:
        from clickhouse_driver import Client
    except ImportError:
        print("❌ Module manquant : pip install clickhouse-driver")
        sys.exit(1)

    print("Connexion à ClickHouse...")
    client = Client(
        host=CH_HOST, port=CH_PORT,
        user=CH_USER, password=CH_PASSWORD,
        database=CH_DB,
        settings={"mutations_sync": 1}  # attend la fin de la mutation avant de rendre la main
    )
    print(f"✅ Connecté à ClickHouse ({CH_HOST}:{CH_PORT}/{CH_DB})\n")

    durations: list[float] = []
    errors = 0

    print(f"Lancement de {NB_UPDATES} mises à jour aléatoires...")
    print("⚠️  ClickHouse : ALTER TABLE UPDATE = mutation asynchrone.")
    print("   mutations_sync=1 force l'attente de la fin (plus lent mais mesurable).\n")

    global_start = time.perf_counter()

    for i in range(NB_UPDATES):
        sale_id = random.randint(1, MAX_SALE_ID)
        delta   = random.choice(DELTAS)

        t0 = time.perf_counter()
        try:
            # ClickHouse ne supporte pas GREATEST() de la même façon ;
            # on utilise multiIf pour garantir quantity >= 1.
            client.execute(
                f"""
                ALTER TABLE {CH_DB}.sales
                UPDATE quantity = multiIf(
                    toInt32(quantity) + {delta} < 1, toUInt8(1),
                    toUInt8(toInt32(quantity) + {delta})
                )
                WHERE sale_id = {sale_id}
                """
            )
        except Exception as exc:
            errors += 1
            if errors <= 5:
                print(f"  ⚠️  Erreur update #{i}: {exc}")
        t1 = time.perf_counter()

        durations.append(t1 - t0)

        if (i + 1) % 1000 == 0:
            elapsed = time.perf_counter() - global_start
            print(f"  {i+1:>6}/{NB_UPDATES}  –  {elapsed:.1f}s écoulées")

    global_end = time.perf_counter()

    _print_results("ClickHouse", durations, global_end - global_start, errors)


# ─────────────────────────────────────────────────────────────
# Affichage des résultats
# ─────────────────────────────────────────────────────────────
def _print_results(engine: str, durations: list[float], total: float, errors: int) -> None:
    if not durations:
        print("Aucune mesure disponible.")
        return

    ms = [d * 1000 for d in durations]   # en millisecondes

    print()
    print("═" * 52)
    print(f"  Résultats – {engine}")
    print("═" * 52)
    print(f"  Updates effectués  : {len(durations)}")
    print(f"  Erreurs            : {errors}")
    print(f"  Temps total        : {total:.2f} s")
    print(f"  Temps moyen/update : {statistics.mean(ms):.2f} ms")
    print(f"  Médiane            : {statistics.median(ms):.2f} ms")
    print(f"  Min                : {min(ms):.2f} ms")
    print(f"  Max                : {max(ms):.2f} ms")
    if len(ms) >= 2:
        print(f"  Écart-type         : {statistics.stdev(ms):.2f} ms")
    print("═" * 52)
    print()
    print("→ Reporter ces valeurs dans le tableau du README.")


# ─────────────────────────────────────────────────────────────
# Point d'entrée
# ─────────────────────────────────────────────────────────────
if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1].lower() not in ("postgres", "clickhouse"):
        print("Usage : python scripts/bench_updates.py postgres|clickhouse")
        sys.exit(1)

    target = sys.argv[1].lower()
    random.seed(42)     # reproductibilité

    if target == "postgres":
        run_postgres()
    else:
        run_clickhouse()
