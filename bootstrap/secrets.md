# Secrets

Aucune valeur de secret n'est versionnée. Chaque projet déclare dans son `project.yaml` les
**noms** des secrets qu'il attend et de leurs clés.

Origine d'un secret, par ordre de préférence :

1. généré par un opérateur, comme les mots de passe des rôles PostgreSQL ;
2. tiré d'un coffre par External Secrets, quand ce service est activé
   ([`services/external-secrets/`](../services/external-secrets/README.md)) ;
3. créé une fois à la main, depuis un fichier local non versionné : la procédure de cette page.

🔶 signale une commande qui modifie le cluster.

## Secrets attendus

```bash
NS=$(yq '.namespace' instances/ssp-cloud/instance.yaml)
PROJET=trade-analysis

# Nom, clés, usage
yq '.secrets[] | .name + " : " + (.keys | join(", ")) + " (" + .description + ")"' projects/$PROJET/project.yaml
```

Hors projets, ArgoCD tient les siens : `argocd-secret`, et `argocd-initial-admin-secret`, à
supprimer après le changement du mot de passe. Les secrets des services, fournis de l'extérieur
ou déployés par la plateforme, sont nommés dans le fichier d'instance :

```bash
F=instances/ssp-cloud/instance.yaml
yq '.s3.secretName, (.services[] | select(.mode != "disabled") | (.secretName, .databaseSecret)) | select(.)' $F
# Rôles PostgreSQL des projets : un secret par rôle (passwordSecret)
yq '.roles[] | .name + " : " + .passwordSecret' projects/$PROJET/project.yaml
```

## Vérification (noms de clés seulement, jamais de valeur)

```bash
for s in $(yq '.secrets[].name' projects/$PROJET/project.yaml); do
  printf '%-32s ' "$s"
  kubectl get secret "$s" -n "$NS" -o go-template='{{range $k, $v := .data}}{{$k}} {{end}}{{"\n"}}' 2>/dev/null \
    || echo "ABSENT"
done
```

## Services de la plateforme et rôles PostgreSQL 🔶

Ces valeurs sont tirées au hasard, une fois, avant la première synchronisation des services.
Elles passent d'une variable de shell au secret par substitution de processus : jamais
affichées, jamais écrites sur le disque. Chaque `kubectl create` échoue si le secret existe.

```bash
F=instances/ssp-cloud/instance.yaml; NS=$(yq '.namespace' $F)
pw() { openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | head -c 32; }
# Mot de passe d'un rôle géré par CloudNativePG : format basic-auth, et l'étiquette qui fait
# relire le secret par l'opérateur quand il change
role_secret() {
  kubectl create secret generic "$1" -n "$NS" --type=kubernetes.io/basic-auth \
    --from-literal=username="$2" --from-file=password=<(printf %s "$3") >/dev/null \
  && kubectl label secret "$1" -n "$NS" cnpg.io/reload=true >/dev/null && echo "$1 créé"
}

# Rôles des projets, tels que leurs project.yaml les déclarent (ici trade-analysis)
W=$(pw); R=$(pw)
role_secret trade-writer-password trade_writer "$W"
role_secret trade-reader-password trade_reader "$R"

# MLflow managed : rôle PostgreSQL, compte administrateur et clé de session fixe
role_secret "$(yq '.services.mlflow.databaseSecret' $F)" mlflow "$(pw)"
kubectl create secret generic "$(yq '.services.mlflow.secretName' $F)" -n "$NS" \
  --from-literal=username=admin --from-file=password=<(pw) --from-file=flask-secret-key=<(pw)

# Clés S3 des services (sauvegarde PostgreSQL, artefacts MLflow) : clés permanentes du stockage
# objet, ici recopiées de celles du projet sans passer par l'écran
kubectl create secret generic "$(yq '.s3.secretName' $F)" -n "$NS" \
  --from-file=AWS_ACCESS_KEY_ID=<(kubectl get secret trade-s3-credentials -n "$NS" -o go-template='{{.data.S3_ACCESS_KEY|base64decode}}') \
  --from-file=AWS_SECRET_ACCESS_KEY=<(kubectl get secret trade-s3-credentials -n "$NS" -o go-template='{{.data.S3_SECRET_KEY|base64decode}}')

# Secret PostgreSQL du projet : même mot de passe que son rôle propriétaire. PGDATABASE est la
# base d'administration, où les outils vérifient l'existence d'un catalogue avant de le créer ;
# PGADMINUSER le rôle qui crée les bases (le rôle propriétaire, sans superutilisateur)
kubectl create secret generic trade-postgres-credentials -n "$NS" \
  --from-literal=PGHOST="$(yq '.services.postgresql.address' $F)" --from-literal=PGPORT=5432 \
  --from-literal=PGUSER=trade_writer --from-file=PGPASSWORD=<(printf %s "$W") \
  --from-literal=PGDATABASE=postgres --from-literal=PGADMINUSER=trade_writer
unset W R
```

Contrôle sans valeur : les deux copies du mot de passe du rôle propriétaire sont identiques.

```bash
g() { kubectl get secret "$1" -n "$NS" -o go-template="{{index .data \"$2\" | base64decode}}"; }
[ "$(g trade-writer-password password | sha256sum)" = "$(g trade-postgres-credentials PGPASSWORD | sha256sum)" ] \
  && echo "mot de passe identique"
```

Changer le mot de passe d'un rôle revient à remplacer **les deux** secrets. L'opérateur applique
le nouveau mot de passe au rôle dès qu'il relit le secret, grâce à l'étiquette.

### Utilisateur MLflow d'un projet 🔶

Une fois `service-mlflow` synchronisé. Le secret du projet est créé d'abord, avec un mot de
passe tiré au hasard. Un pod éphémère crée ensuite l'utilisateur avec le compte administrateur,
en lisant les deux secrets par variables d'environnement : aucune valeur ne passe par la
session.

```bash
URI=$(yq '.services.mlflow.address' $F)
kubectl create secret generic trade-mlflow-credentials -n "$NS" --from-env-file=<(
  printf 'MLFLOW_TRACKING_URI=%s\nMLFLOW_TRACKING_USERNAME=trade-analysis\nMLFLOW_TRACKING_PASSWORD=%s\n' "$URI" "$(openssl rand -hex 24)")

IMAGE=$(kubectl get deploy mlflow -n "$NS" -o jsonpath='{.spec.template.spec.containers[0].image}')
kubectl run mlflow-utilisateur -n "$NS" --rm -i --restart=Never --image="$IMAGE" --quiet --overrides="$(jq -n --arg img "$IMAGE" --arg admin "$(yq '.services.mlflow.secretName' $F)" '{spec: {
  securityContext: {runAsNonRoot: true, runAsUser: 1000, seccompProfile: {type: "RuntimeDefault"}},
  containers: [{name: "mlflow-utilisateur", image: $img, stdin: true, stdinOnce: true,
    command: ["python", "-"],
    env: [{name: "ADMIN_USER", valueFrom: {secretKeyRef: {name: $admin, key: "username"}}},
          {name: "ADMIN_PW", valueFrom: {secretKeyRef: {name: $admin, key: "password"}}}],
    envFrom: [{secretRef: {name: "trade-mlflow-credentials"}}],
    securityContext: {allowPrivilegeEscalation: false, capabilities: {drop: ["ALL"]}}}]}}')" <<'PY'
import os, requests
uri, user, pw = (os.environ[k] for k in ("MLFLOW_TRACKING_URI", "MLFLOW_TRACKING_USERNAME", "MLFLOW_TRACKING_PASSWORD"))
admin = (os.environ["ADMIN_USER"], os.environ["ADMIN_PW"])
r = requests.post(f"{uri}/api/2.0/mlflow/users/create", json={"username": user, "password": pw}, auth=admin, timeout=30)
if "RESOURCE_ALREADY_EXISTS" in r.text:
    r = requests.patch(f"{uri}/api/2.0/mlflow/users/update-password", json={"username": user, "password": pw}, auth=admin, timeout=30)
r.raise_for_status(); print("utilisateur prêt :", user)
PY
```

L'utilisateur lit tout (`defaultPermission: READ` du service) et gère les expériences qu'il
crée. La même commande, relancée après un changement de mot de passe dans le secret, aligne
MLflow sur le secret.

## Création d'un secret manquant 🔶

À ne faire que pour un secret **absent**. `kubectl create` échoue si le secret existe déjà, ce qui
évite tout écrasement.

Les valeurs sont saisies dans un fichier **local**, hors du dépôt, dans `~/.platform-secrets/`
(droits `600`). `.gitignore` exclut `*.env`, `.env*` et `.platform-secrets/`.

```bash
NOM=trade-s3-credentials
umask 077 && mkdir -p ~/.platform-secrets

# 1. Fichier à compléter dans un éditeur : une ligne par clé attendue, la valeur après le signe égal
NOM=$NOM yq '.secrets[] | select(.name == strenv(NOM)) | .keys[] | . + "="' \
  projects/$PROJET/project.yaml > ~/.platform-secrets/$NOM.env

# 2. Création depuis le fichier complété
kubectl create secret generic $NOM -n "$NS" --from-env-file="$HOME/.platform-secrets/$NOM.env"

# 3. Vérification des clés (commande ci-dessus), puis suppression du fichier local
shred -u "$HOME/.platform-secrets/$NOM.env"
```

Où trouver les valeurs de `trade-analysis` :

| Secret | Source |
|---|---|
| `trade-postgres-credentials` | service PostgreSQL : [section ci-dessus](#services-de-la-plateforme-et-rôles-postgresql-) |
| `trade-s3-credentials` | clés permanentes d'un compte de service du stockage objet |
| `trade-mlflow-credentials` | adresse **interne** du service MLflow (fichier d'instance) et utilisateur du projet : [section ci-dessus](#utilisateur-mlflow-dun-projet-) |
| `comtrade-api-credentials` | portail développeur UN Comtrade |
| `trade-superset-credentials` | valeurs tirées au hasard une fois, ci-dessous |

**Superset** 🔶 :

```bash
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

`SUPERSET_SECRET_KEY` ne doit plus changer ensuite : elle chiffre les sessions et les mots de
passe enregistrés dans Superset. Le mot de passe administrateur se relit au besoin avec
`kubectl get secret … -o jsonpath`, dans un terminal personnel, jamais dans un journal partagé.
