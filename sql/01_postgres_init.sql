-- =============================================================
-- 01_postgres_init.sql
-- Création de la base retail, de la table sales et génération
-- de 50 000 000 lignes via generate_series.
--
-- Connexion initiale : psql -h localhost -U admin -d postgres
-- Temps estimé de génération : 15 à 45 min selon le matériel.
-- Espace disque estimé : ~8-12 Go (sans index)
-- =============================================================

-- 1. Créer la base retail (si elle n'existe pas déjà)
-- Cette instruction doit être exécutée depuis psql en tant que superuser,
-- PAS à l'intérieur d'un bloc de transaction (DO $$).
-- Lancez-la manuellement si nécessaire :
--   CREATE DATABASE retail;
--   \c retail

-- 2. Créer la table sales
DROP TABLE IF EXISTS sales;

CREATE TABLE sales (
    sale_id     BIGINT          NOT NULL,
    sale_date   TIMESTAMP       NOT NULL,
    customer_id INTEGER         NOT NULL,
    product_id  INTEGER         NOT NULL,
    store_id    SMALLINT        NOT NULL,
    quantity    SMALLINT        NOT NULL,
    unit_price  NUMERIC(10,2)   NOT NULL,
    discount    NUMERIC(5,2)    NOT NULL DEFAULT 0
);

-- 3. Générer 50 000 000 lignes
--    On insère par batch de 10M pour réduire la pression mémoire.
--    Chaque batch utilise generate_series + fonctions de distribution aléatoire.

-- Batch 1 : lignes 1 à 10 000 000
INSERT INTO sales (sale_id, sale_date, customer_id, product_id, store_id, quantity, unit_price, discount)
SELECT
    s                                                                AS sale_id,
    -- date aléatoire entre 2020-01-01 et 2024-12-31 (5 ans)
    TIMESTAMP '2020-01-01' + (random() * INTERVAL '1826 days')      AS sale_date,
    (random() * 1999999 + 1)::INTEGER                               AS customer_id,
    (random() * 149999  + 1)::INTEGER                               AS product_id,
    (random() * 249     + 1)::SMALLINT                              AS store_id,
    (random() * 4       + 1)::SMALLINT                              AS quantity,
    -- prix entre 2.00 et 500.00
    ROUND((random() * 498 + 2)::NUMERIC, 2)                        AS unit_price,
    -- remise uniquement sur ~25 % des ventes (sinon 0)
    CASE WHEN random() < 0.25
         THEN ROUND((random() * 49 + 1)::NUMERIC, 2)
         ELSE 0
    END                                                             AS discount
FROM generate_series(1, 10000000) AS s;

-- Batch 2 : lignes 10 000 001 à 20 000 000
INSERT INTO sales (sale_id, sale_date, customer_id, product_id, store_id, quantity, unit_price, discount)
SELECT
    s,
    TIMESTAMP '2020-01-01' + (random() * INTERVAL '1826 days'),
    (random() * 1999999 + 1)::INTEGER,
    (random() * 149999  + 1)::INTEGER,
    (random() * 249     + 1)::SMALLINT,
    (random() * 4       + 1)::SMALLINT,
    ROUND((random() * 498 + 2)::NUMERIC, 2),
    CASE WHEN random() < 0.25 THEN ROUND((random() * 49 + 1)::NUMERIC, 2) ELSE 0 END
FROM generate_series(10000001, 20000000) AS s;

-- Batch 3 : lignes 20 000 001 à 30 000 000
INSERT INTO sales (sale_id, sale_date, customer_id, product_id, store_id, quantity, unit_price, discount)
SELECT
    s,
    TIMESTAMP '2020-01-01' + (random() * INTERVAL '1826 days'),
    (random() * 1999999 + 1)::INTEGER,
    (random() * 149999  + 1)::INTEGER,
    (random() * 249     + 1)::SMALLINT,
    (random() * 4       + 1)::SMALLINT,
    ROUND((random() * 498 + 2)::NUMERIC, 2),
    CASE WHEN random() < 0.25 THEN ROUND((random() * 49 + 1)::NUMERIC, 2) ELSE 0 END
FROM generate_series(20000001, 30000000) AS s;

-- Batch 4 : lignes 30 000 001 à 40 000 000
INSERT INTO sales (sale_id, sale_date, customer_id, product_id, store_id, quantity, unit_price, discount)
SELECT
    s,
    TIMESTAMP '2020-01-01' + (random() * INTERVAL '1826 days'),
    (random() * 1999999 + 1)::INTEGER,
    (random() * 149999  + 1)::INTEGER,
    (random() * 249     + 1)::SMALLINT,
    (random() * 4       + 1)::SMALLINT,
    ROUND((random() * 498 + 2)::NUMERIC, 2),
    CASE WHEN random() < 0.25 THEN ROUND((random() * 49 + 1)::NUMERIC, 2) ELSE 0 END
FROM generate_series(30000001, 40000000) AS s;

-- Batch 5 : lignes 40 000 001 à 50 000 000
INSERT INTO sales (sale_id, sale_date, customer_id, product_id, store_id, quantity, unit_price, discount)
SELECT
    s,
    TIMESTAMP '2020-01-01' + (random() * INTERVAL '1826 days'),
    (random() * 1999999 + 1)::INTEGER,
    (random() * 149999  + 1)::INTEGER,
    (random() * 249     + 1)::SMALLINT,
    (random() * 4       + 1)::SMALLINT,
    ROUND((random() * 498 + 2)::NUMERIC, 2),
    CASE WHEN random() < 0.25 THEN ROUND((random() * 49 + 1)::NUMERIC, 2) ELSE 0 END
FROM generate_series(40000001, 50000000) AS s;

-- 4. Vérification du nombre de lignes
SELECT COUNT(*) AS total_lignes FROM sales;
-- Résultat attendu : 50 000 000

-- 5. Créer les index utiles pour les requêtes benchmark
--    (à créer APRÈS l'insert pour aller plus vite)
CREATE INDEX CONCURRENTLY idx_sales_sale_id   ON sales (sale_id);
CREATE INDEX CONCURRENTLY idx_sales_store_id  ON sales (store_id);
CREATE INDEX CONCURRENTLY idx_sales_sale_date ON sales (sale_date);
CREATE INDEX CONCURRENTLY idx_sales_customer  ON sales (customer_id);
CREATE INDEX CONCURRENTLY idx_sales_product   ON sales (product_id);
-- Index composite pour la window function (store_id, sale_id)
CREATE INDEX CONCURRENTLY idx_sales_store_sale ON sales (store_id, sale_id);

-- 6. Mettre à jour les statistiques du planificateur
ANALYZE sales;

-- 7. Résumé de la table
SELECT
    pg_size_pretty(pg_total_relation_size('sales')) AS taille_totale,
    pg_size_pretty(pg_relation_size('sales'))       AS taille_donnees,
    pg_size_pretty(pg_indexes_size('sales'))        AS taille_index;
