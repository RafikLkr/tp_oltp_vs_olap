-- =============================================================
-- 03_queries_postgres.sql – Requêtes benchmark PostgreSQL
-- Base : retail   Table : sales   Lignes : 50 000 000
--
-- Activation du chronomètre :
--   psql -h localhost -U admin -d retail
--   \timing on
--
-- Conseil : lancer chaque requête 3 fois et noter le 1er run
-- séparément (cold cache), puis la médiane des runs suivants.
-- =============================================================

-- ─────────────────────────────────────────────────────────────
-- Requête A — Window Function
-- Pour toutes les ventes dont sale_id > 49 900 000, calculer :
--   • le chiffre d'affaires (CA) de la vente
--   • la moyenne des CA des 86 400 ventes précédentes du même
--     magasin (fenêtre glissante)
--
-- IMPORTANT : la window function doit être calculée sur
-- l'ENSEMBLE des données (CTE full_data) AVANT d'appliquer
-- le filtre sale_id > 49 900 000, sinon les 86 400 précédentes
-- ne seraient cherchées que dans le sous-ensemble filtré.
-- ─────────────────────────────────────────────────────────────
\echo '=== Requête A : Window Function ==='
\timing on

WITH full_data AS (
    SELECT
        sale_id,
        store_id,
        quantity * unit_price - discount                       AS ca_vente,
        AVG(quantity * unit_price - discount) OVER (
            PARTITION BY store_id
            ORDER BY sale_id
            ROWS BETWEEN 86400 PRECEDING AND 1 PRECEDING
        )                                                      AS ca_moy_86400_prec
    FROM sales
)
SELECT
    sale_id,
    store_id,
    ROUND(ca_vente::NUMERIC, 2)          AS ca_vente,
    ROUND(ca_moy_86400_prec::NUMERIC, 2) AS ca_moy_86400_prec
FROM full_data
WHERE sale_id > 49900000
ORDER BY store_id, sale_id;

-- ─────────────────────────────────────────────────────────────
-- Requête B — CA par magasin, par année, par mois
-- Agrégation complète des 50M lignes.
-- ─────────────────────────────────────────────────────────────
\echo '=== Requête B : CA par magasin / année / mois ==='

SELECT
    store_id,
    EXTRACT(YEAR  FROM sale_date)::INTEGER AS annee,
    EXTRACT(MONTH FROM sale_date)::INTEGER AS mois,
    SUM(quantity * unit_price - discount)  AS ca_total,
    COUNT(*)                               AS nb_ventes
FROM sales
GROUP BY store_id, annee, mois
ORDER BY store_id, annee, mois;

-- ─────────────────────────────────────────────────────────────
-- Requête C — Top 20 produits par chiffre d'affaires
-- ─────────────────────────────────────────────────────────────
\echo '=== Requête C : Top 20 produits ==='

SELECT
    product_id,
    SUM(quantity * unit_price - discount)  AS ca_total,
    COUNT(*)                               AS nb_ventes,
    AVG(unit_price)                        AS prix_moyen
FROM sales
GROUP BY product_id
ORDER BY ca_total DESC
LIMIT 20;

-- ─────────────────────────────────────────────────────────────
-- Requête D — Panier moyen par client
-- ─────────────────────────────────────────────────────────────
\echo '=== Requête D : Panier moyen par client ==='

SELECT
    customer_id,
    COUNT(*)                                          AS nb_achats,
    ROUND(AVG(quantity * unit_price - discount), 2)  AS panier_moyen,
    ROUND(SUM(quantity * unit_price - discount), 2)  AS ca_total_client
FROM sales
GROUP BY customer_id
ORDER BY panier_moyen DESC
LIMIT 100;
-- Note : LIMIT 100 pour l'affichage ; retirer pour un benchmark pur
