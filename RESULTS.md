# Résultats du TP — PostgreSQL (OLTP) vs ClickHouse (OLAP)

Exécution réalisée le 2026-07-06 sur un run de validation à **échelle réduite : 1 000 000 lignes**
(au lieu des 50 000 000 prévues par le protocole complet du README). L'objectif était de vérifier
que l'ensemble du pipeline fonctionne (génération → export → import → benchmarks) avant de lancer
un run en taille réelle, plus long (15-45 min rien que pour la génération PostgreSQL).

Les tendances observées ci-dessous sont cohérentes avec les résultats attendus à pleine échelle,
mais les ratios exacts seraient probablement plus marqués avec 50M lignes.

---

## 1. Vérification des données

| Base | Lignes |
|------|--------|
| PostgreSQL (`retail.sales`) | 1 000 000 |
| ClickHouse (`retail.sales`) | 1 000 000 |

Comptages identiques des deux côtés après export/import CSV.

---

## 2. Requêtes analytiques (OLAP)

| Requête | PostgreSQL | ClickHouse | Ratio PG/CH |
|---------|-----------|-----------|-------------|
| A — Window function (moyenne glissante sur 86 400 ventes précédentes, par magasin) | 2.36 s | 0.24 s | ~10x |
| B — CA par magasin / année / mois | 3.00 s | 0.033 s | ~90x |
| C — Top 20 produits par chiffre d'affaires | 1.56 s | 0.10 s | ~15x |
| D — Panier moyen par client (top 100) | 2.12 s | 0.16 s | ~13x |

**Interprétation** : ClickHouse domine largement sur toutes les requêtes d'agrégation, grâce à son
stockage colonnaire (seules les colonnes utiles sont lues), sa compression, et sa vectorisation.
L'écart est particulièrement marqué sur la requête B (agrégation complète par groupes), le cas
d'usage le plus favorable au moteur `MergeTree`.

---

## 3. Benchmark des mises à jour (OLTP)

| Moteur | Nb updates | Temps moyen / update | Médiane | Min | Max |
|--------|-----------|----------------------|---------|-----|-----|
| PostgreSQL | 500 | 5.11 ms | 4.99 ms | 2.61 ms | 13.37 ms |
| ClickHouse | 30 | 2 392.54 ms | 2 125.06 ms | 1 525.93 ms | 3 862.63 ms |

*(Échantillon ClickHouse réduit à 30 updates car chaque `ALTER TABLE UPDATE` avec `mutations_sync=1`
réécrit des blocs de données entiers — largement plus coûteux qu'un `UPDATE` PostgreSQL indexé.)*

**Interprétation** : PostgreSQL est ici environ **470 fois plus rapide** que ClickHouse pour des
mises à jour ligne par ligne. C'est le résultat clé attendu du TP : ClickHouse n'est pas conçu pour
ce type d'opération (mutation asynchrone qui réécrit des parts entières), alors que PostgreSQL
modifie une ligne en O(log n) grâce à ses index B-tree et son moteur MVCC.

---

## 4. Conclusion

Les résultats confirment le principe de complémentarité des deux moteurs :

- **ClickHouse (OLAP)** : à privilégier pour les agrégations massives, le reporting et les
  dashboards analytiques.
- **PostgreSQL (OLTP)** : à privilégier pour les transactions ACID et les mises à jour fréquentes
  ligne par ligne (panier, paiement, stocks).

Une architecture réaliste combine les deux : PostgreSQL comme base transactionnelle, avec réplication
(CDC ou export périodique) vers ClickHouse pour l'analyse décisionnelle.

---

## 5. Incident rencontré pendant l'exécution

Le fichier `docker-compose.yml` montait initialement `./sql` comme volume
`docker-entrypoint-initdb.d` sur le conteneur PostgreSQL. Ce mécanisme Docker exécute
automatiquement tous les scripts SQL du dossier monté au **premier démarrage** du conteneur
(sur un volume de données vide).

Conséquence : `01_postgres_init.sql` (qui génère 50 000 000 lignes) s'est exécuté automatiquement
et silencieusement dans la base `postgres` par défaut — en parallèle du run de validation manuel
effectué dans la base `retail`. Cela a saturé le CPU du conteneur (100 %) pendant la construction
des index sur cette table fantôme, perturbé les connexions réseau externes (TCP) vers PostgreSQL,
et provoqué un redémarrage du moteur (récupération automatique via WAL, sans perte de données).

**Résolution** :
1. Le processus PostgreSQL responsable (`CREATE INDEX CONCURRENTLY` sur la table fantôme) a été
   identifié via `pg_stat_activity` puis interrompu avec `pg_terminate_backend()`.
2. La table fantôme de 50M lignes (6.5 Go) a été supprimée de la base `postgres`.
3. Le montage `./sql:/docker-entrypoint-initdb.d` a été retiré de `docker-compose.yml` : les
   scripts SQL du dossier `sql/` doivent être exécutés manuellement, comme décrit dans le README,
   et non plus automatiquement au démarrage du conteneur.

Ce point illustre un piège classique des images Docker officielles PostgreSQL/MySQL : tout script
placé dans `docker-entrypoint-initdb.d` s'exécute automatiquement sur un volume vierge, ce qui peut
entrer en conflit avec une procédure d'initialisation manuelle documentée par ailleurs.
