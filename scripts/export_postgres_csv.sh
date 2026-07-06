#!/usr/bin/env bash
# =============================================================
# export_postgres_csv.sh
# Exporte la table sales de PostgreSQL vers un fichier CSV
# avec header, dans le dossier /data (monté depuis ./data).
#
# Usage :
#   bash scripts/export_postgres_csv.sh
#
# Prérequis :
#   • Les conteneurs sont démarrés (docker compose up -d)
#   • La table retail.sales est peuplée (50M lignes)
#
# Temps estimé : 5 à 20 min selon le matériel (disque I/O)
# Taille estimée du CSV : ~6-8 Go non compressé
# =============================================================
set -euo pipefail

# ── Paramètres ───────────────────────────────────────────────
PG_CONTAINER="tp_postgres"
PG_USER="${POSTGRES_USER:-admin}"
PG_DB="retail"
CSV_FILE="/data/sales.csv"          # chemin DANS le conteneur
CSV_LOCAL="./data/sales.csv"        # chemin sur l'hôte

echo "╔══════════════════════════════════════════════════╗"
echo "║  Export PostgreSQL → CSV                         ║"
echo "╚══════════════════════════════════════════════════╝"
echo ""
echo "Base     : ${PG_DB}"
echo "Table    : sales"
echo "Fichier  : ${CSV_LOCAL}"
echo ""

# ── Vérification que le conteneur est démarré ────────────────
if ! docker inspect "${PG_CONTAINER}" &>/dev/null; then
    echo "❌ Conteneur '${PG_CONTAINER}' introuvable."
    echo "   Lancer d'abord : docker compose up -d"
    exit 1
fi

# ── Vérification du nombre de lignes avant export ────────────
echo "⏳ Vérification du nombre de lignes dans PostgreSQL..."
ROW_COUNT=$(docker exec "${PG_CONTAINER}" psql -U "${PG_USER}" -d "${PG_DB}" -t -c \
    "SELECT COUNT(*) FROM sales;" 2>/dev/null | tr -d ' ')

if [[ -z "${ROW_COUNT}" ]]; then
    echo "❌ Impossible de compter les lignes. La table existe-t-elle ?"
    exit 1
fi

echo "   → ${ROW_COUNT} lignes trouvées."
echo ""

# ── Export CSV avec header via COPY ──────────────────────────
echo "⏳ Export en cours... (peut prendre plusieurs minutes)"
START=$(date +%s)

docker exec "${PG_CONTAINER}" psql -U "${PG_USER}" -d "${PG_DB}" -c \
    "\\COPY sales TO '${CSV_FILE}' WITH (FORMAT CSV, HEADER true, DELIMITER ',')"

END=$(date +%s)
ELAPSED=$((END - START))

echo ""
echo "✅ Export terminé en ${ELAPSED} secondes."

# ── Vérification du fichier produit ──────────────────────────
if [[ -f "${CSV_LOCAL}" ]]; then
    SIZE=$(du -sh "${CSV_LOCAL}" | cut -f1)
    LINE_COUNT=$(wc -l < "${CSV_LOCAL}")
    echo "   Fichier : ${CSV_LOCAL}"
    echo "   Taille  : ${SIZE}"
    echo "   Lignes  : ${LINE_COUNT} (header inclus)"
else
    echo "❌ Fichier non trouvé sur l'hôte : ${CSV_LOCAL}"
    echo "   Vérifier que ./data est bien monté dans le conteneur."
    exit 1
fi

echo ""
echo "Prochaine étape : bash scripts/import_clickhouse_csv.sh"
