-- =============================================================
-- 02_clickhouse_init.sql
-- Création de la base retail et de la table sales dans ClickHouse.
--
-- Exécution :
--   clickhouse-client -h localhost --user admin --password admin123
--   Puis coller ce script, ou :
--   clickhouse-client -h localhost --user admin --password admin123 \
--       --multiquery < sql/02_clickhouse_init.sql
-- =============================================================

-- 1. Créer la base retail
CREATE DATABASE IF NOT EXISTS retail;

-- 2. Créer la table sales
--    Moteur MergeTree : moteur principal ClickHouse pour les données analytiques.
--    PARTITION BY toYYYYMM(sale_date) : partitionnement mensuel – optimise les
--    requêtes filtrées par période et facilite la gestion du cycle de vie des données.
--    ORDER BY (store_id, sale_id) : clé de tri primaire sur disque.
--    Choisie pour favoriser les requêtes de type "agrégation par magasin"
--    (requête b) et la window function par store_id (requête a).

DROP TABLE IF EXISTS retail.sales;

CREATE TABLE retail.sales
(
    sale_id     UInt64,
    sale_date   DateTime,
    customer_id UInt32,
    product_id  UInt32,
    store_id    UInt16,
    quantity    UInt8,
    unit_price  Decimal(10, 2),
    discount    Decimal(5, 2)
)
ENGINE = MergeTree()
PARTITION BY toYYYYMM(sale_date)
ORDER BY (store_id, sale_id)
SETTINGS index_granularity = 8192;

-- 3. Vérifier la structure de la table
DESCRIBE TABLE retail.sales;

-- Note : l'insertion des données se fait via import CSV depuis PostgreSQL.
-- Voir scripts/export_postgres_csv.sh et scripts/import_clickhouse_csv.sh.
--
-- Après import, vérifier le nombre de lignes :
--   SELECT count() FROM retail.sales;
-- Résultat attendu : 50 000 000
