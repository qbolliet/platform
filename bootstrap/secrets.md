# Secrets attendus dans le namespace `user-qbollietdgddi`

Aucune valeur de secret n'est versionnée dans ce dépôt. Il ne porte que les **noms** des
secrets et de leurs clés. Les charts ne créent aucun secret à partir d'une valeur : ils
référencent des secrets existants par leur nom.

Ordre de préférence pour l'origine d'un secret :

1. secret généré par un opérateur (ex. CloudNativePG, un Secret par rôle géré) : après la
   migration des services avec état (P-02) ;
2. `ExternalSecret` alimenté par le Vault du SSP Cloud : brouillons prêts, **inactifs**
   (voir plus bas) ;
3. secret d'amorçage créé une fois à la main depuis un fichier local non versionné : la
   situation actuelle.

## Inventaire

| Secret | Clés | Origine actuelle | Lu par |
|---|---|---|---|
| `trade-postgres-credentials` | `PGHOST`, `PGPORT`, `PGUSER`, `PGPASSWORD`, `PGDATABASE`, `PGADMINUSER` | créé à la main d'après le service Onyxia PostgreSQL `postgresql-cnpg-82431` (même instance et même utilisateur que son Secret de découverte) | backend (`postgres.existingSecret`), frontend (lecture du catalogue de service, `global.dashboard.readerSecret`) |
| `trade-s3-credentials` | `S3_ACCESS_KEY`, `S3_SECRET_KEY` | créé à la main : compte de service Minio du SSP Cloud | backend (`secretEnv` → `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`), frontend (`global.dashboard.s3Secret`) |
| `trade-mlflow-credentials` | `MLFLOW_TRACKING_URI` (URL **interne** du service, `http://mlflow-284750`), `MLFLOW_TRACKING_USERNAME`, `MLFLOW_TRACKING_PASSWORD` | créé à la main d'après le service Onyxia MLflow `mlflow-284750` | backend (`mlflow.existingSecret`) |
| `comtrade-api-credentials` | `COMTRADE_FREE_SUBSCRIPTION_KEY`, `COMTRADE_PREMIUM_INSTITUTIONNAL_SUBSCRIPTION_KEY` | créé à la main : portail développeur UN Comtrade. Nom hors préfixe `trade-`, celui que lit la production | backend (`secretEnv`) |
| `trade-superset-credentials` | `SUPERSET_SECRET_KEY`, `ADMIN_USERNAME`, `ADMIN_PASSWORD`, `DB_PASS` | à vérifier : à créer une fois s'il manque (valeurs tirées au hasard, commande ci-dessous) | frontend (`global.dashboard.credentialsSecret` : pods Superset, base de métadonnées, Job d'import) |
| `argocd-secret` | clé de session, mot de passe administrateur | créé vide par le chart ArgoCD, rempli par ArgoCD | instance ArgoCD |
| `argocd-initial-admin-secret` | `password` | généré par ArgoCD au premier démarrage, **à supprimer** après le changement du mot de passe | amorçage seulement |

Les secrets propres aux services Onyxia (Secrets de découverte `discoverable-*`, comptes
internes) appartiennent à ces services. Ce dépôt ne les référence pas.

## Vérification (noms de clés seulement, jamais de valeur)

```bash
NS=user-qbollietdgddi
for s in trade-postgres-credentials trade-s3-credentials trade-mlflow-credentials \
         comtrade-api-credentials trade-superset-credentials; do
  printf '%-32s ' "$s"
  kubectl get secret "$s" -n "$NS" -o go-template='{{range $k, $v := .data}}{{$k}} {{end}}{{"\n"}}' 2>/dev/null \
    || echo "ABSENT"
done
```

## Création d'un secret manquant (amorçage)

À ne faire que pour un secret **absent**. `kubectl create` échoue si le secret existe déjà,
ce qui évite tout écrasement.

Les valeurs sont saisies dans un fichier d'environnement **local**, hors du dépôt, dans
`~/.platform-secrets/` (droits `600`). Ce fichier n'est jamais versionné : `.gitignore`
exclut `*.env`, `.env*` et `.platform-secrets/`.

```bash
NS=user-qbollietdgddi
umask 077 && mkdir -p ~/.platform-secrets

# 1. Fichier local, une ligne CLÉ=valeur par clé (éditeur, jamais dans l'historique du shell)
#    ~/.platform-secrets/trade-s3-credentials.env :
#      S3_ACCESS_KEY=<valeur>
#      S3_SECRET_KEY=<valeur>

# 2. Création depuis le fichier
kubectl create secret generic trade-s3-credentials -n "$NS" \
  --from-env-file="$HOME/.platform-secrets/trade-s3-credentials.env"

# 3. Vérification des clés, puis suppression du fichier local
kubectl get secret trade-s3-credentials -n "$NS" -o go-template='{{range $k, $v := .data}}{{$k}} {{end}}{{"\n"}}'
shred -u "$HOME/.platform-secrets/trade-s3-credentials.env"
```

Même procédure pour chaque secret, avec un fichier `~/.platform-secrets/<secret>.env` qui
porte exactement les clés de l'inventaire.

**Superset** (`trade-superset-credentials`), valeurs tirées au hasard une fois :

```bash
NS=user-qbollietdgddi
umask 077 && mkdir -p ~/.platform-secrets
{
  echo "SUPERSET_SECRET_KEY=$(openssl rand -base64 48 | tr -d '\n')"
  echo "ADMIN_USERNAME=admin"
  echo "ADMIN_PASSWORD=$(openssl rand -base64 24 | tr -d '\n')"
  echo "DB_PASS=$(openssl rand -hex 24)"
} > ~/.platform-secrets/trade-superset-credentials.env
kubectl create secret generic trade-superset-credentials -n "$NS" \
  --from-env-file="$HOME/.platform-secrets/trade-superset-credentials.env"
shred -u ~/.platform-secrets/trade-superset-credentials.env
```

`SUPERSET_SECRET_KEY` ne doit plus changer ensuite : elle chiffre les sessions et les mots
de passe enregistrés dans Superset. Le mot de passe administrateur se relit au besoin
avec `kubectl get secret … -o jsonpath`, dans un terminal personnel, jamais dans un
journal partagé.

## External Secrets (proposition inactive)

L'opérateur External Secrets est installé sur le cluster et le Vault du SSP Cloud est
joignable depuis le namespace. Des brouillons sont prêts :

- `bootstrap/external-secrets/secret-store.yaml` : `SecretStore` `vault` du namespace ;
- `projects/trade-analysis/external-secrets/external-secrets.yaml` : un `ExternalSecret`
  par secret de l'inventaire, mêmes noms, mêmes clés.

Ils sont **inactifs** : aucune Application ne les référence et personne ne les applique.
Les secrets actuels restent en service.

Activation, après validation explicite :

1. Choisir la méthode d'authentification au Vault : authentification Kubernetes si le
   Vault du SSP Cloud la propose, sinon jeton (il expire : à renouveler). Compléter les
   marqueurs `<VAULT_ADDR>`, `<VAULT_KV_MOUNT>` et `<VAULT_PROJECT_PATH>`.
2. Vérifier la version de l'API installée :
   `kubectl get crd externalsecrets.external-secrets.io -o jsonpath='{.spec.versions[*].name}'`.
3. Recopier les valeurs actuelles dans le Vault, depuis l'interface du Vault ou sa CLI, à
   la main, sans fichier intermédiaire versionné.
4. Si l'authentification l'exige, créer le seul secret d'amorçage `vault-token` (clé
   `token`) depuis `~/.platform-secrets/vault-token.env`, avec la procédure ci-dessus.
5. Ajouter dans `apps/` une Application qui pointe sur ces dossiers (synchronisation
   manuelle d'abord, sans finaliseur de cascade). Vérifier que chaque `ExternalSecret`
   est `SecretSynced` et que les clés sont inchangées. Le comportement d'adoption d'un
   Secret existant (`creationPolicy: Owner`) est à vérifier sur la version de
   l'opérateur ; à défaut, passer d'abord par `Merge`.
