#!/usr/bin/env bash
# =============================================================
# check_counts.sh
# Vérifie que PostgreSQL et ClickHouse ont le même nombre de
# lignes dans la table sales. Affiche un résumé et un statut.
#
# Usage :
#   bash scripts/check_counts.sh
# =============================================================
set -euo pipefail

# ── Paramètres ───────────────────────────────────────────────
PG_CONTAINER="tp_postgres"
CH_CONTAINER="tp_clickhouse"
PG_USER="${POSTGRES_USER:-admin}"
CH_USER="${CLICKHOUSE_USER:-admin}"
CH_PASSWORD="${CLICKHOUSE_PASSWORD:-admin123}"
PG_DB="retail"
CH_DB="retail"
TABLE="sales"
EXPECTED=50000000

echo "╔══════════════════════════════════════════════════╗"
echo "║  Vérification des comptages                      ║"
echo "╚══════════════════════════════════════════════════╝"
echo ""

# ── Comptage PostgreSQL ───────────────────────────────────────
echo "⏳ Comptage PostgreSQL (peut prendre ~30 secondes)..."
PG_COUNT=$(docker exec "${PG_CONTAINER}" psql -U "${PG_USER}" -d "${PG_DB}" -t -c \
    "SELECT COUNT(*) FROM ${TABLE};" 2>/dev/null | tr -d ' \n')

if [[ -z "${PG_COUNT}" ]]; then
    echo "❌ Impossible de contacter PostgreSQL ou la table est vide."
    PG_COUNT="ERREUR"
fi

# ── Comptage ClickHouse ───────────────────────────────────────
echo "⏳ Comptage ClickHouse (quasi-instantané)..."
CH_COUNT=$(docker exec "${CH_CONTAINER}" clickhouse-client \
    --user "${CH_USER}" \
    --password "${CH_PASSWORD}" \
    --database "${CH_DB}" \
    --query "SELECT count() FROM ${TABLE}" 2>/dev/null | tr -d ' \n')

if [[ -z "${CH_COUNT}" ]]; then
    echo "❌ Impossible de contacter ClickHouse ou la table est vide."
    CH_COUNT="ERREUR"
fi

# ── Affichage du résultat ─────────────────────────────────────
echo ""
echo "┌─────────────────────────────────────────────────┐"
printf "│  %-20s %25s │\n" "Base"        "Nombre de lignes"
echo "├─────────────────────────────────────────────────┤"
printf "│  %-20s %25s │\n" "PostgreSQL"  "${PG_COUNT}"
printf "│  %-20s %25s │\n" "ClickHouse"  "${CH_COUNT}"
printf "│  %-20s %25s │\n" "Attendu"     "${EXPECTED}"
echo "└─────────────────────────────────────────────────┘"
echo ""

# ── Verdict ──────────────────────────────────────────────────
if [[ "${PG_COUNT}" == "${CH_COUNT}" && "${PG_COUNT}" == "${EXPECTED}" ]]; then
    echo "✅ Parfait : les deux bases ont exactement ${EXPECTED} lignes."
elif [[ "${PG_COUNT}" == "${CH_COUNT}" && "${PG_COUNT}" != "ERREUR" ]]; then
    echo "⚠️  Les deux bases sont identiques (${PG_COUNT} lignes)"
    echo "   mais le total attendu est ${EXPECTED}."
    echo "   Vérifier que la génération est complète."
elif [[ "${PG_COUNT}" != "${CH_COUNT}" ]]; then
    echo "❌ Divergence : PostgreSQL=${PG_COUNT}, ClickHouse=${CH_COUNT}."
    echo "   Relancer l'import CSV ou vérifier les erreurs d'import."
fi
