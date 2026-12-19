# PostgreSQL

Métadonnées des catalogues DuckLake des projets, et de MLflow. Un `Cluster` CloudNativePG
partagé, déployé par l'Application `service-postgresql`, synchronisé sans élagage ni
suppression en cascade.

## Ce que le chart crée

| Ressource | Rôle |
|---|---|
| `Cluster` (nom de la release) | serveur PostgreSQL 17, une instance, volume de `services.postgresql.storage` |
| rôles gérés (`spec.managed.roles`) | un par élément de `declarations.roles`, plus `mlflow` si MLflow est `managed` ; mot de passe lu dans `passwordSecret` |
| `Database`, une par base | bases des projets (`declarations.databases`), plus `mlflow` et `mlflow_auth` ; `databaseReclaimPolicy: retain` : la base survit à sa ressource |
| Job `PostSync` par rôle propriétaire | droits de lecture des rôles `access: read` sur les bases de leur projet, objets existants et futurs |
| `ScheduledBackup` | sauvegarde de base quotidienne, la première dès la création |

Le Service d'écriture `<release>-rw` est l'adresse transmise aux projets : le chart refuse de se
rendre si `services.postgresql.address` dit autre chose.

**Version majeure** : au plus celle de `pg_dump` dans les images des projets. Un client refuse
de sauvegarder un serveur plus récent que lui, et la maintenance des pipelines en dépend. La
lire avant toute montée de version majeure :

```bash
docker run --rm --entrypoint pg_dump <image du projet> --version   # ou dans un pod du projet
```

## Valeurs du fichier d'instance

| Champ | Contenu |
|---|---|
| `services.postgresql.address` | `<release>-rw`, la release étant le nom du service |
| `services.postgresql.storage` | taille du volume, agrandissable en place |
| `s3.secretName` | clés S3 de la sauvegarde (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`) |
| `services.mlflow.databaseSecret` | mot de passe du rôle `mlflow`, si MLflow est `managed` |

## Secrets attendus avant la synchronisation

Au format `kubernetes.io/basic-auth` (`username` = nom du rôle, `password`) : un par rôle, nommé
par son `passwordSecret`. Sans lui, l'opérateur ne crée pas le rôle. Création :
[`bootstrap/secrets.md`](../../bootstrap/secrets.md).

## Sauvegarde

Archivage continu des WAL et sauvegardes de base dans
`s3://<bucket>/<backup.prefix>/<nom du Cluster>/`, conservés `backup.retention` (voir
`values.yaml`).

Le mécanisme est l'archivage intégré à l'opérateur (`spec.backup.barmanObjectStore`), et non le
plugin Barman Cloud : la ressource `objectstores.barmancloud.cnpg.io` du plugin n'est accordée
ni au rôle `admin` du namespace ni à ArgoCD. **Cet archivage est retiré en CloudNativePG
1.31.0** : avant que le cluster y monte, obtenir ce droit des administrateurs, puis passer au
plugin (ressource `ObjectStore`, `spec.plugins` du Cluster, `method: plugin` de la
planification). Version installée :

```bash
NS=$(yq '.namespace' instances/ssp-cloud/instance.yaml)
kubectl get pods -n "$NS" -l cnpg.io/cluster -o jsonpath='{..metadata.annotations.cnpg\.io/operatorVersion}'
kubectl auth can-i create objectstores.barmancloud.cnpg.io -n "$NS"
```

Contrôle de la sauvegarde, essai de restauration et restauration de données perdues :
[runbook](../../docs/sauvegarde-restauration.md).
