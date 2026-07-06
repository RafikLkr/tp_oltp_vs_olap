# TP — PostgreSQL (OLTP) vs ClickHouse (OLAP)

Comparaison de performances sur **50 millions de lignes** de ventes retail (250 magasins, 2020-2025).

---

## Arborescence

```
compare_db/
├── docker-compose.yml
├── .env.example
├── README.md
├── data/                          ← dossier partagé hôte ↔ conteneurs (CSV)
├── sql/
│   ├── 01_postgres_init.sql       ← création table + génération 50M lignes
│   ├── 02_clickhouse_init.sql     ← création table ClickHouse
│   ├── 03_queries_postgres.sql    ← requêtes benchmark PostgreSQL
│   └── 04_queries_clickhouse.sql  ← requêtes benchmark ClickHouse
└── scripts/
    ├── export_postgres_csv.sh     ← exporte sales.csv depuis PostgreSQL
    ├── import_clickhouse_csv.sh   ← importe sales.csv dans ClickHouse
    ├── check_counts.sh            ← vérifie que les deux bases ont 50M lignes
    └── bench_updates.py           ← 10 000 updates aléatoires (PG ou CH)
```

---

## Prérequis matériel

| Ressource | Minimum recommandé |
|-----------|-------------------|
| RAM | 16 Go (32 Go conseillé) |
| Disque libre | 30 Go |
| CPU | 4 cœurs |

> **Attention** : la génération des 50 millions de lignes dans PostgreSQL prend
> entre 15 et 45 minutes selon le matériel. Prévoir l'espace disque suffisant.

---

## Étape 0 — Préparation

```bash
# Copier le fichier d'environnement
cp .env.example .env

# Créer le dossier de données partagé (s'il n'existe pas)
mkdir -p data
```

---

## Étape 1 — Lancer les conteneurs

```bash
docker compose up -d
```

Vérifier que les deux conteneurs sont bien démarrés :

```bash
docker compose ps
```

Résultat attendu :

```
NAME            IMAGE                              STATUS
tp_clickhouse   clickhouse/clickhouse-server:...   Up
tp_postgres     postgres:16                        Up
```

Attendre quelques secondes que ClickHouse soit complètement initialisé :

```bash
docker compose logs clickhouse | tail -5
```

---

## Étape 2 — PostgreSQL : créer et peupler la base

### Ouvrir le client PostgreSQL

```bash
docker exec -it tp_postgres psql -U admin -d postgres
```

### Afficher les bases existantes

```sql
\l
```

### Créer la base retail

```sql
CREATE DATABASE retail;
```

### Se connecter à retail

```sql
\c retail
```

### Générer les 50 millions de lignes

Depuis le terminal de l'hôte (hors psql) :

```bash
docker exec -i tp_postgres psql -U admin -d retail < sql/01_postgres_init.sql
```

> Cette commande prend **15 à 45 minutes**. Le script insère les données par
> batch de 10 millions de lignes, crée les index, puis lance `ANALYZE`.

Vérifier le résultat :

```bash
docker exec tp_postgres psql -U admin -d retail -c "SELECT COUNT(*) FROM sales;"
```

Résultat attendu : `50000000`

---

## Étape 3 — ClickHouse : créer la table

```bash
docker exec -i tp_clickhouse clickhouse-client \
    --user admin --password admin123 \
    --multiquery < sql/02_clickhouse_init.sql
```

---

## Étape 4 — Transférer les données PostgreSQL → ClickHouse

### 4a. Exporter PostgreSQL en CSV

```bash
bash scripts/export_postgres_csv.sh
```

Le fichier `./data/sales.csv` est créé (~6-8 Go).

### 4b. Importer le CSV dans ClickHouse

```bash
bash scripts/import_clickhouse_csv.sh
```

### 4c. Vérifier que les deux bases ont 50 millions de lignes

```bash
bash scripts/check_counts.sh
```

---

## Étape 5 — Benchmarks analytiques

### Mesurer les temps

**PostgreSQL** — activer le chronomètre dans psql :

```bash
docker exec -it tp_postgres psql -U admin -d retail
```

```sql
\timing on
-- Coller ensuite les requêtes de sql/03_queries_postgres.sql
```

**ClickHouse** — le temps s'affiche automatiquement à la fin de chaque requête.
Pour mesurer depuis le shell :

```bash
docker exec -it tp_clickhouse clickhouse-client \
    --user admin --password admin123 \
    --database retail \
    --time \
    --query "SELECT ..."
```

Ou pour exécuter le fichier complet :

```bash
docker exec -i tp_clickhouse clickhouse-client \
    --user admin --password admin123 \
    --database retail \
    --multiquery < sql/04_queries_clickhouse.sql
```

> **Conseil** : lancer chaque requête **3 fois** et noter le premier run
> séparément (cache froid), puis retenir la médiane des 2 runs suivants
> (cache chaud). Les résultats sont très différents selon le cache !

---

## Étape 6 — Benchmark des mises à jour

Le script réalise 10 000 updates aléatoires et mesure le temps total et
le temps moyen par opération.

### Prérequis Python

```bash
pip install psycopg2-binary clickhouse-driver
```

### Lancer le benchmark PostgreSQL

```bash
python scripts/bench_updates.py postgres
```

### Lancer le benchmark ClickHouse

```bash
python scripts/bench_updates.py clickhouse
```

> **Note ClickHouse** : `ALTER TABLE UPDATE` est une **mutation asynchrone**.
> Le script utilise `mutations_sync=1` pour attendre la fin réelle de chaque
> mutation, ce qui rend la comparaison équitable mais ralentit considérablement
> ClickHouse. C'est précisément l'un des points clés du TP.

---

## Tableau de résultats

Remplir après chaque exécution. Lancer chaque requête au moins 3 fois.

| Requête | PostgreSQL (1er run) | PostgreSQL (médiane) | ClickHouse (1er run) | ClickHouse (médiane) | Ratio PG/CH |
|---------|---------------------|---------------------|---------------------|---------------------|-------------|
| A — Window Function | _____ s | _____ s | _____ s | _____ s | _____ |
| B — CA magasin/année/mois | _____ s | _____ s | _____ s | _____ s | _____ |
| C — Top 20 produits | _____ s | _____ s | _____ s | _____ s | _____ |
| D — Panier moyen client | _____ s | _____ s | _____ s | _____ s | _____ |
| 10 000 updates (total) | _____ s | — | _____ s | — | _____ |
| 10 000 updates (moy/op) | _____ ms | — | _____ ms | — | _____ |

---

## Schéma de la table `sales`

| Colonne | PostgreSQL | ClickHouse | Description |
|---------|-----------|-----------|-------------|
| `sale_id` | `BIGINT` | `UInt64` | Identifiant unique de la vente (1 → 50M) |
| `sale_date` | `TIMESTAMP` | `DateTime` | Date et heure de la vente (2020-2025) |
| `customer_id` | `INTEGER` | `UInt32` | Client parmi 2 millions |
| `product_id` | `INTEGER` | `UInt32` | Produit parmi 150 000 |
| `store_id` | `SMALLINT` | `UInt16` | Magasin parmi 250 |
| `quantity` | `SMALLINT` | `UInt8` | Quantité achetée (1 à 5) |
| `unit_price` | `NUMERIC(10,2)` | `Decimal(10,2)` | Prix unitaire (2 € à 500 €) |
| `discount` | `NUMERIC(5,2)` | `Decimal(5,2)` | Remise (0 sur 75 % des ventes) |

**Formule CA d'une vente** : `quantity * unit_price - discount`

---

## Explication des choix de conception ClickHouse

### Moteur MergeTree

Le moteur `MergeTree` est le moteur principal de ClickHouse pour les données
analytiques. Il trie les données sur disque selon la clé `ORDER BY`, ce qui
permet des lectures séquentielles très rapides lors des scans massifs.

### `PARTITION BY toYYYYMM(sale_date)`

Le partitionnement mensuel permet à ClickHouse d'**ignorer entièrement les
partitions** non concernées par une requête filtrée sur une période de temps.
Il facilite aussi la gestion du cycle de vie des données (suppression d'une
partition = suppression d'un mois entier en millisecondes).

### `ORDER BY (store_id, sale_id)`

La clé de tri primaire est choisie pour optimiser :
- la **window function** (partition par store_id, ordre par sale_id)
- les **agrégations par magasin** (requête B)

Les données physiquement triées par `store_id` sont lues en accès séquentiel
pour toutes les requêtes qui filtrent ou groupent par magasin.

---

## Conclusion attendue

### Requêtes analytiques (OLAP) — Avantage ClickHouse

ClickHouse est conçu pour les **scans massifs et les agrégations** :

- Stockage **colonnaire** : seules les colonnes utiles sont lues depuis le disque.
- **Compression** par colonne (les données similaires se compressent mieux).
- **Vectorisation** : les calculs s'appliquent sur des blocs de données, pas ligne par ligne.
- **Partitionnement** : les partitions non pertinentes sont complètement ignorées.

Pour les requêtes B, C, D (agrégations sur 50M lignes), ClickHouse devrait être
**5 à 50 fois plus rapide** que PostgreSQL selon le matériel et les paramètres.

### Mises à jour ligne par ligne (OLTP) — Avantage PostgreSQL

PostgreSQL est conçu pour les **transactions ACID ligne par ligne** :

- `UPDATE` modifie une ligne spécifique en O(log n) grâce aux index B-tree.
- La transaction est atomique, cohérente, isolée et durable immédiatement.
- Le moteur MVCC permet des lectures concurrentes sans blocage.

ClickHouse n'est **pas conçu pour les updates ligne par ligne** :
`ALTER TABLE UPDATE` est une **mutation asynchrone** qui réécrit des blocs
entiers de données. C'est 10 à 1000 fois plus lent que PostgreSQL pour ce cas.

### Recommandations d'architecture

| Cas d'usage | Base recommandée |
|-------------|-----------------|
| Site e-commerce (commandes, stocks, sessions) | **PostgreSQL** |
| Dashboard analytics, reporting temps réel | **ClickHouse** |
| Logs applicatifs, métriques | **ClickHouse** |
| Panier d'achat, paiement | **PostgreSQL** |
| Data Lake, entrepôt de données | **ClickHouse** |

> **Conclusion clé** : on ne remplace pas PostgreSQL par ClickHouse.
> Les deux bases sont **complémentaires**. Une architecture typique d'un grand
> retailer utilise PostgreSQL comme base transactionnelle principale et
> réplique les données vers ClickHouse (via CDC ou exports périodiques) pour
> les analyses décisionnelles.

---

## Commandes utiles

```bash
# Arrêter les conteneurs
docker compose down

# Arrêter et supprimer les volumes (réinitialisation complète)
docker compose down -v

# Logs en temps réel
docker compose logs -f postgres
docker compose logs -f clickhouse

# Taille de la table dans PostgreSQL
docker exec tp_postgres psql -U admin -d retail -c \
  "SELECT pg_size_pretty(pg_total_relation_size('sales'));"

# Taille de la table dans ClickHouse
docker exec tp_clickhouse clickhouse-client \
  --user admin --password admin123 \
  --query "SELECT formatReadableSize(sum(bytes)) FROM system.parts WHERE table='sales' AND database='retail';"
```
