# Sauvegarde et restauration de PostgreSQL

Le `Cluster` du service [`postgresql`](../services/postgresql/README.md) porte les métadonnées
des catalogues DuckLake et celles de MLflow. Les fichiers Parquet des catalogues et les
artefacts de MLflow sont sur S3 et ne passent pas par cette sauvegarde. Un catalogue restauré
désigne les fichiers tels qu'ils étaient à l'instant restauré : un fichier supprimé depuis, par
une maintenance du catalogue, manquera.

🔶 signale une commande qui modifie le cluster ou le stockage objet.

## Ce qui est sauvegardé

| Élément | Fréquence | Emplacement |
|---|---|---|
| WAL (journal des transactions) | en continu, au plus tard toutes les 5 minutes | `s3://<bucket>/<backup.prefix>/<Cluster>/wals/` |
| sauvegarde de base | `backup.schedule` de `services/postgresql/values.yaml` (heure UTC), et une dès la création du Cluster | `s3://<bucket>/<backup.prefix>/<Cluster>/base/` |

Les deux sont conservés `backup.retention`. Une restauration part d'une sauvegarde de base et
rejoue les WAL jusqu'à l'instant voulu, ou jusqu'à la fin de l'archive.

Variables utilisées par toutes les commandes de cette page :

```bash
F=instances/ssp-cloud/instance.yaml
NS=$(yq '.namespace' $F)
BUCKET=$(yq '.s3.bucket' $F); ENDPOINT=https://$(yq '.s3.endpoint' $F); REGION=$(yq '.s3.region' $F)
S3_SECRET=$(yq '.s3.secretName' $F)
PREFIX=$(yq '.backup.prefix' services/postgresql/values.yaml)
CLUSTER=postgresql   # release du service, nom du Cluster
```

## Contrôle de l'état (lecture seule)

```bash
# Sauvegardes de base et leur issue
kubectl get backup -n "$NS" -o custom-columns=NOM:.metadata.name,PHASE:.status.phase,ERREUR:.status.error,FIN:.status.stoppedAt
# Archivage continu : condition du Cluster, puis dernier WAL archivé et échecs
kubectl get cluster "$CLUSTER" -n "$NS" \
  -o jsonpath='{range .status.conditions[?(@.type=="ContinuousArchiving")]}{.status} {.message}{"\n"}{end}'
kubectl exec -n "$NS" "$CLUSTER-1" -c postgres -- \
  psql -X -At -c "select last_archived_wal, last_archived_time, failed_count, last_failed_wal from pg_stat_archiver"
# Fenêtre de restauration possible
kubectl get cluster "$CLUSTER" -n "$NS" -o jsonpath='{.status.firstRecoverabilityPoint} → {.status.lastSuccessfulBackup}{"\n"}'
```

Contenu du chemin S3, avec les clés des services, sans les afficher :

```bash
g() { kubectl get secret "$S3_SECRET" -n "$NS" -o go-template="{{index .data \"$1\" | base64decode}}"; }
env -u AWS_SESSION_TOKEN AWS_ACCESS_KEY_ID="$(g AWS_ACCESS_KEY_ID)" AWS_SECRET_ACCESS_KEY="$(g AWS_SECRET_ACCESS_KEY)" \
  aws s3 ls --recursive --summarize "s3://$BUCKET/$PREFIX/" --endpoint-url "$ENDPOINT" --region "$REGION" | tail -3
```

## Essai de restauration

À faire après chaque changement de la sauvegarde (version de l'opérateur, de PostgreSQL, du
chemin), et au moins une fois par trimestre. L'essai crée un `Cluster` temporaire, hors
ArgoCD : c'est la seule ressource de ce dépôt appliquée à la main hors amorçage. Elle est
supprimée à la fin de l'essai.

Le Cluster temporaire **n'a pas de section `backup`**. Avec une telle section, il archiverait
dans le chemin du Cluster d'origine : deux serveurs écriraient alors les mêmes fichiers S3.

Joué le 2026-12-19 : sauvegarde de base de 11:13 et WAL jusqu'à 12:43 rejoués (timeline 2).
Les trois catalogues comparés étaient identiques.

**1. Empreintes de référence**, prises sur le Cluster d'origine alors qu'aucun pipeline
n'écrit. Pour chaque table du schéma `public` : nombre de lignes et md5 du contenu trié.

```bash
cat > /tmp/empreintes.sql <<'SQL'
\pset format unaligned
\pset fieldsep ' | '
\pset tuples_only on
SET TimeZone = 'UTC';
SET extra_float_digits = 3;
select format('select %L, count(*), md5(coalesce(string_agg(t::text, E''\n'' order by t::text), '''')) from public.%I t', tablename, tablename) from pg_tables where schemaname = 'public' order by tablename \gexec
SQL
BASES="demo_eurostat demo_comtrade demo_vulnerabilities"   # catalogues à comparer
for db in $BASES; do
  kubectl exec -i -n "$NS" "$CLUSTER-1" -c postgres -- psql -X -q -At -d "$db" < /tmp/empreintes.sql > "/tmp/empreintes-origine-$db.txt"
done
```

**2. Cluster temporaire** 🔶, reconstruit depuis la sauvegarde. Sans `recoveryTarget`, il rejoue
les WAL jusqu'à la fin de l'archive. Pour un instant précis, ajouter sous `recovery` :
`recoveryTarget: {targetTime: "2026-12-19 12:00:00+00"}`.

```bash
T=$CLUSTER-essai-restauration
IMAGE=$(kubectl get cluster "$CLUSTER" -n "$NS" -o jsonpath='{.spec.imageName}')
cat > /tmp/essai-restauration.yaml <<EOF
apiVersion: postgresql.cnpg.io/v1
kind: Cluster
metadata:
  name: $T
  namespace: $NS
spec:
  instances: 1
  imageName: $IMAGE
  enableSuperuserAccess: false
  storage:
    size: 5Gi
  resources:
    requests: {cpu: 250m, memory: 512Mi}
    limits: {memory: 2Gi}
  bootstrap:
    recovery:
      source: sauvegarde
  externalClusters:
    - name: sauvegarde
      barmanObjectStore:
        serverName: $CLUSTER
        destinationPath: s3://$BUCKET/$PREFIX
        endpointURL: $ENDPOINT
        s3Credentials:
          accessKeyId: {name: $S3_SECRET, key: AWS_ACCESS_KEY_ID}
          secretAccessKey: {name: $S3_SECRET, key: AWS_SECRET_ACCESS_KEY}
        wal: {compression: gzip}
        data: {compression: gzip}
EOF
kubectl apply --dry-run=server -f /tmp/essai-restauration.yaml
kubectl apply -f /tmp/essai-restauration.yaml
kubectl wait --for=condition=Ready "cluster/$T" -n "$NS" --timeout=20m
```

**3. Comparaison** : timeline 2 (restauration terminée par une promotion), puis empreintes
identiques à celles de l'origine.

```bash
kubectl exec -n "$NS" "$T-1" -c postgres -- psql -X -At -c "select 'timeline ' || timeline_id from pg_control_checkpoint()"
for db in $BASES; do
  kubectl exec -i -n "$NS" "$T-1" -c postgres -- psql -X -q -At -d "$db" < /tmp/empreintes.sql > "/tmp/empreintes-restaure-$db.txt"
  diff "/tmp/empreintes-origine-$db.txt" "/tmp/empreintes-restaure-$db.txt" \
    && echo "$db : identique ($(wc -l < "/tmp/empreintes-restaure-$db.txt") tables)"
done
```

**4. Suppression** 🔶 du Cluster temporaire. Ses volumes, services et secrets partent avec lui.

```bash
kubectl delete cluster "$T" -n "$NS" --wait=true
kubectl get cluster,pvc,pods,svc,secret -n "$NS" -o name | grep "$T" || echo "aucun reste"
rm -f /tmp/empreintes*.txt /tmp/essai-restauration.yaml
```

## Restaurer des données perdues

**Une base abîmée, Cluster intact** (table supprimée, catalogue corrompu) : non jouée à ce
jour.

1. Cluster temporaire restauré à l'instant qui précède l'incident (essai ci-dessus, étape 2,
   avec `recoveryTarget`).
2. Rejeu de la base dans le Cluster d'origine, en une transaction 🔶. Avant, prévenir les
   projets concernés et suspendre leurs planifications.

   ```bash
   DB=<base>
   kubectl exec -n "$NS" "$T-1" -c postgres -- pg_dump --no-owner --no-privileges -d "$DB" > "/tmp/$DB.sql"
   tail -n 5 "/tmp/$DB.sql" | grep -q -- '-- PostgreSQL database dump complete'   # dump complet
   # Base vidée puis remplie, sous le rôle propriétaire déclaré par le projet
   { echo 'SET ROLE <rôle propriétaire>;'; echo 'DROP SCHEMA public CASCADE; CREATE SCHEMA public;'; cat "/tmp/$DB.sql"; } \
     | kubectl exec -i -n "$NS" "$CLUSTER-1" -c postgres -- psql -X -q -v ON_ERROR_STOP=1 --single-transaction -d "$DB"
   rm -f "/tmp/$DB.sql"
   ```

   Le dump passe par un fichier vérifié complet. Sur un flux coupé, psql validerait une base
   incomplète. Les droits de lecture sont rétablis par les droits par défaut du rôle
   propriétaire, ou par une nouvelle synchronisation de `service-postgresql`, qui relance le
   Job des droits.
3. Suppression du Cluster temporaire (étape 4).

**Cluster perdu** (volume détruit) : non jouée à ce jour. ArgoCD recrée un Cluster vide, mais
celui-ci refuse d'archiver dans un chemin qui contient l'archive d'un autre serveur
(`barman-cloud-check-wal-archive`). Avant la synchronisation, changer `backup.prefix` dans
`services/postgresql/values.yaml` par un commit, et garder l'ancien chemin jusqu'à la fin de la
restauration. Les données reviennent ensuite base par base, depuis un Cluster temporaire qui
lit l'**ancien** chemin. Enfin, supprimer l'ancien chemin une fois la première sauvegarde de
base du nouveau réussie.

## CloudNativePG 1.31.0

L'archivage intégré (`barmanObjectStore`, dans le Cluster comme dans `externalClusters`) est
retiré en 1.31.0. Le passage au plugin Barman Cloud change les commandes de cette page :
`plugin` au lieu de `barmanObjectStore` dans `externalClusters`, avec une ressource
`ObjectStore`. Voir le README du service pour les droits à obtenir.
