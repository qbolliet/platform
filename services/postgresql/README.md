# PostgreSQL

## État actuel : service Onyxia

| Élément | Valeur |
|---|---|
| Release | `postgresql-cnpg-82431`, chart `postgresql-cnpg-0.5.1` (`inseefrlab/helm-charts-databases`, CloudNativePG) |
| Opérateur | CloudNativePG, présent sur le cluster (CRD `clusters`, `backups`, `scheduledbackups`, `databases` ; droit de créer un `Cluster` dans le namespace). Version non relevée |
| Bases de trade-analysis | `comtrade`, `eurostat`, `vulnerabilities`, `serving` : métadonnées des catalogues DuckLake |
| Secret lu par les projets | `trade-postgres-credentials` (`PGHOST`, `PGPORT`, `PGUSER`, `PGPASSWORD`, `PGDATABASE`, `PGADMINUSER`), créé à la main : même instance et même utilisateur que le Secret de découverte `discoverable-postgresql-cnpg-82431` |
| Rôle de lecture seule | `trade_reader` **n'existe pas encore** : Superset lit le catalogue avec les identifiants du pipeline |

Accès réseau : les NetworkPolicies du service laissent entrer les pods du namespace
(tâches du pipeline, pré-vol, Superset).

## Cible (P-02)

Un `Cluster` CloudNativePG partagé, déclaré ici, synchronisé par ArgoCD
(`automated` + `selfHeal`, **sans** élagage ni suppression en cascade) :

- sauvegardes continues vers S3 (archivage WAL et `ScheduledBackup`). Le mécanisme suit la
  version de l'opérateur, à lire sur le cluster :
  `kubectl get deployment -A -l app.kubernetes.io/name=cloudnative-pg -o jsonpath='{..image}'`.
  À partir de la 1.26, c'est le plugin Barman Cloud plutôt que `barmanObjectStore` ;
- rôles gérés (`spec.managed.roles`) : `trade_writer` (pipeline) et `trade_reader`
  (frontend), mots de passe dans des Secrets générés par l'opérateur ;
- une ressource `Database` par catalogue, **noms inchangés**, `databaseReclaimPolicy:
  retain` ;
- migration des données par dump et restauration, dans une fenêtre sans exécution, avec
  comparaison des snapshots DuckLake avant et après.

Le projet décrit ses bases et ses rôles dans `deploy/platform/databases.yaml` et
`deploy/platform/roles.yaml` du dépôt `trade-analysis`. Ces fragments seront reportés ici
en P-02.

Runbook de sauvegarde et de restauration : à écrire en P-02.
