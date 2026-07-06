#!/usr/bin/env bash
# =============================================================
# import_clickhouse_csv.sh
# Importe le fichier sales.csv (généré par export_postgres_csv.sh)
# dans la table retail.sales de ClickHouse.
#
# Usage :
#   bash scripts/import_clickhouse_csv.sh
#
# Prérequis :
#   • Les conteneurs sont démarrés (docker compose up -d)
#   • sql/02_clickhouse_init.sql a été exécuté (table créée)
#   • ./data/sales.csv existe (généré par export_postgres_csv.sh)
#
# Temps estimé : 5 à 30 min selon le matériel
# =============================================================
set -euo pipefail

# ── Paramètres ───────────────────────────────────────────────
CH_CONTAINER="tp_clickhouse"
CH_USER="${CLICKHOUSE_USER:-admin}"
CH_PASSWORD="${CLICKHOUSE_PASSWORD:-admin123}"
CH_DB="retail"
CH_TABLE="sales"
CSV_FILE="/data/sales.csv"          # chemin DANS le conteneur
CSV_LOCAL="./data/sales.csv"        # chemin sur l'hôte

echo "╔══════════════════════════════════════════════════╗"
echo "║  Import CSV → ClickHouse                         ║"
echo "╚══════════════════════════════════════════════════╝"
echo ""
echo "Base    : ${CH_DB}"
echo "Table   : ${CH_TABLE}"
echo "Fichier : ${CSV_LOCAL}"
echo ""

# ── Vérification que le fichier CSV existe ───────────────────
if [[ ! -f "${CSV_LOCAL}" ]]; then
    echo "❌ Fichier CSV introuvable : ${CSV_LOCAL}"
    echo "   Lancer d'abord : bash scripts/export_postgres_csv.sh"
    exit 1
fi

# ── Vérification que le conteneur est démarré ────────────────
if ! docker inspect "${CH_CONTAINER}" &>/dev/null; then
    echo "❌ Conteneur '${CH_CONTAINER}' introuvable."
    echo "   Lancer d'abord : docker compose up -d"
    exit 1
fi

# ── Vérification que la table ClickHouse existe ──────────────
echo "⏳ Vérification de la table ClickHouse..."
TABLE_EXISTS=$(docker exec "${CH_CONTAINER}" clickhouse-client \
    --user "${CH_USER}" \
    --password "${CH_PASSWORD}" \
    --query "EXISTS TABLE ${CH_DB}.${CH_TABLE}" 2>/dev/null || echo "0")

if [[ "${TABLE_EXISTS}" != "1" ]]; then
    echo "❌ Table ${CH_DB}.${CH_TABLE} introuvable dans ClickHouse."
    echo "   Exécuter d'abord : sql/02_clickhouse_init.sql"
    exit 1
fi

echo "   → Table ${CH_DB}.${CH_TABLE} trouvée."
echo ""

# ── Import CSV (format CSVWithNames = CSV avec ligne de header) ──
echo "⏳ Import en cours... (peut prendre plusieurs minutes)"
START=$(date +%s)

# clickhouse-client lit depuis stdin ou depuis un fichier via cat
# CSVWithNames : ClickHouse lit la première ligne comme noms de colonnes
docker exec -i "${CH_CONTAINER}" clickhouse-client \
    --user "${CH_USER}" \
    --password "${CH_PASSWORD}" \
    --database "${CH_DB}" \
    --query "INSERT INTO ${CH_TABLE} FORMAT CSVWithNames" \
    < "${CSV_LOCAL}"

END=$(date +%s)
ELAPSED=$((END - START))

echo ""
echo "✅ Import terminé en ${ELAPSED} secondes."

# ── Vérification du nombre de lignes après import ────────────
echo ""
echo "⏳ Vérification du nombre de lignes importées..."
ROW_COUNT=$(docker exec "${CH_CONTAINER}" clickhouse-client \
    --user "${CH_USER}" \
    --password "${CH_PASSWORD}" \
    --database "${CH_DB}" \
    --query "SELECT count() FROM ${CH_TABLE}" 2>/dev/null)

echo "   → ${ROW_COUNT} lignes dans ClickHouse."
echo ""
echo "Prochaine étape : bash scripts/check_counts.sh"
