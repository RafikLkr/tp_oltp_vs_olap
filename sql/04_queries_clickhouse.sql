-- =============================================================
-- 04_queries_clickhouse.sql – Requêtes benchmark ClickHouse
-- Base : retail   Table : retail.sales   Lignes : 50 000 000
--
-- Connexion :
--   clickhouse-client -h localhost --user admin --password admin123 \
--       --database retail
--
-- Mesure du temps :
--   clickhouse-client -h localhost --user admin --password admin123 \
--       --database retail --time --query "SELECT ..."
--
-- Ou depuis le client interactif : chaque requête affiche le temps
-- automatiquement (ex : "1 rows in set. Elapsed: 0.042 sec.")
-- =============================================================

-- ─────────────────────────────────────────────────────────────
-- Requête A — Window Function
-- Même logique que PostgreSQL : la fenêtre glissante de 86 400
-- ventes précédentes du même magasin doit être calculée sur
-- l'ensemble des données AVANT le filtre sale_id > 49 900 000.
--
-- ClickHouse supporte les window functions depuis la v21.
-- Syntaxe identique à SQL standard.
-- ─────────────────────────────────────────────────────────────
-- === Requête A : Window Function ===

WITH full_data AS (
    SELECT
        sale_id,
        store_id,
        quantity * unit_price - discount                        AS ca_vente,
        avg(quantity * unit_price - discount) OVER (
            PARTITION BY store_id
            ORDER BY sale_id
            ROWS BETWEEN 86400 PRECEDING AND 1 PRECEDING
        )                                                       AS ca_moy_86400_prec
    FROM retail.sales
)
SELECT
    sale_id,
    store_id,
    round(ca_vente, 2)          AS ca_vente,
    round(ca_moy_86400_prec, 2) AS ca_moy_86400_prec
FROM full_data
WHERE sale_id > 49900000
ORDER BY store_id, sale_id;

-- ─────────────────────────────────────────────────────────────
-- Requête B — CA par magasin, par année, par mois
-- ClickHouse excelle ici grâce au stockage colonnaire :
-- seules les colonnes utiles sont lues depuis le disque.
-- ─────────────────────────────────────────────────────────────
-- === Requête B : CA par magasin / année / mois ===

SELECT
    store_id,
    toYear(sale_date)  AS annee,
    toMonth(sale_date) AS mois,
    sum(quantity * unit_price - discount) AS ca_total,
    count()                               AS nb_ventes
FROM retail.sales
GROUP BY store_id, annee, mois
ORDER BY store_id, annee, mois;

-- ─────────────────────────────────────────────────────────────
-- Requête C — Top 20 produits par chiffre d'affaires
-- ─────────────────────────────────────────────────────────────
-- === Requête C : Top 20 produits ===

SELECT
    product_id,
    sum(quantity * unit_price - discount) AS ca_total,
    count()                               AS nb_ventes,
    avg(unit_price)                       AS prix_moyen
FROM retail.sales
GROUP BY product_id
ORDER BY ca_total DESC
LIMIT 20;

-- ─────────────────────────────────────────────────────────────
-- Requête D — Panier moyen par client
-- ─────────────────────────────────────────────────────────────
-- === Requête D : Panier moyen par client ===

SELECT
    customer_id,
    count()                                       AS nb_achats,
    round(avg(quantity * unit_price - discount), 2) AS panier_moyen,
    round(sum(quantity * unit_price - discount), 2) AS ca_total_client
FROM retail.sales
GROUP BY customer_id
ORDER BY panier_moyen DESC
LIMIT 100;
-- Note : LIMIT 100 pour l'affichage ; retirer pour un benchmark pur
