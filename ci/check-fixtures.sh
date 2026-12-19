#!/usr/bin/env bash
# Vérifications sur les instances fictives, après `ci/render.sh` :
# 1. l'API reçoit les catalogues des seuls projets qui en déclarent, avec le secret de lecture
#    choisi par le projet ;
# 2. le chart racine refuse les déclarations dangereuses ou incomplètes ;
# 3. les charts des services refusent des valeurs d'instance incohérentes, et se rendent avec
#    des valeurs fictives complètes, y compris l'interface web facultative d'Argo Workflows.
# Un refus qui cesse de fonctionner ne se verrait dans aucun rendu réussi.
#
# Usage : ci/check-fixtures.sh   (après ci/render.sh ; outils requis : helm, yq v4, kubeconform)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RENDERED="${RENDER_DIR:-$ROOT/build/rendered}"
TREE="$ROOT/build/fixtures"
failures=0

[ -d "$TREE" ] || { echo "ERREUR: copie de test absente, lancer ci/render.sh d'abord" >&2; exit 1; }

catalogs="$(yq '.data."values.yaml" | from_yaml | .declarations.catalogs | keys | join(",")' \
  "$RENDERED/autre-hebergeur/resources/service-api.yaml")"
if [ "$catalogs" = "exemple,forecast_toy_serving" ]; then
  echo "-- API : seuls les catalogues déclarés sont transmis"
else
  echo "ERREUR: catalogues transmis à l'API : '$catalogs', attendu 'exemple,forecast_toy_serving'" >&2
  failures=$((failures + 1))
fi
reader="$(yq '.data."values.yaml" | from_yaml | .declarations.catalogs.forecast_toy_serving.postgres.existingSecret' \
  "$RENDERED/autre-hebergeur/resources/service-api.yaml")"
if [ "$reader" = "forecast-toy-reader-password" ]; then
  echo "-- API : compte de lecture du projet transmis"
else
  echo "ERREUR: secret de lecture transmis à l'API : '$reader', attendu 'forecast-toy-reader-password'" >&2
  failures=$((failures + 1))
fi

# Refus attendu : description, modification de l'instance fictive (yq), extrait de l'erreur
refuses() {
  local description="$1" change="$2" expected="$3" output
  mkdir -p "$TREE/instances/refus"
  yq "$change" "$TREE/instances/autre-hebergeur/instance.yaml" > "$TREE/instances/refus/instance.yaml"
  if output="$(helm template platform "$TREE" --set instance=refus 2>&1)"; then
    echo "ERREUR: $description : accepté à tort" >&2
    failures=$((failures + 1))
  elif [[ "$output" != *"$expected"* ]]; then
    echo "ERREUR: $description : refusé pour une autre raison : $output" >&2
    failures=$((failures + 1))
  else
    echo "-- refusé : $description"
  fi
}

refuses "étiquette d'image mobile" \
  '.projects.trade-analysis.environments.cloud.imageTag = "main"' "étiquette d'image immuable"
refuses "étiquette d'image absente" \
  'del(.projects.trade-analysis.environments.cloud.imageTag)' 'variable ${image.tag} inconnue'
refuses "variable non fournie par l'instance" \
  'del(.services.argo-workflows.version)' 'variable ${services.argo-workflows.version} inconnue'
refuses "service requis désactivé" \
  '.services.mlflow = {"mode": "disabled"}' 'service requis désactivé, mlflow'
refuses "projet sans dossier" \
  '.projects.inconnu.environments.prod = {}' 'projects/inconnu/project.yaml : fichier absent'
refuses "environnement inconnu du projet" \
  '.projects.exemple-web.environments.inconnu = {}' 'environnement absent'
refuses "composant inconnu du projet" \
  '.projects.exemple-web.environments.prod = {"imageTag": "1.0.0", "components": ["inconnu"]}' 'composant absent'
refuses "nom d'hôte pris deux fois" \
  '.services.api.host = "trade"' "Nom d'hôte trade déclaré deux fois"
# Projet fictif dont l'API lirait avec le compte d'écriture, écrit le temps du contrôle
mkdir -p "$TREE/projects/refus-api"
yq '.name = "refus-api"
  | .roles[0].passwordSecret = "exemple-writer-password"
  | .environments.prod.api.catalogs.exemple.postgres = {"existingSecret": "exemple-writer-password"}' \
  "$TREE/projects/exemple-api/project.yaml" > "$TREE/projects/refus-api/project.yaml"
cp -r "$TREE/projects/exemple-api/values" "$TREE/projects/refus-api/"
refuses "API lisant avec le compte d'écriture" \
  'del(.projects.exemple-api) | .projects.refus-api.environments.prod = {}' \
  'secret de lecture ni rôle access: read ni secret déclaré, exemple-writer-password'
rm -rf "$TREE/projects/refus-api"
# Chart écarté le temps du contrôle, puis remis : ce script se relance sans nouveau rendu
mv "$TREE/services/api/Chart.yaml" "$TREE/services/api/Chart.absent"
refuses "service managed sans chart" '.' "services/api/Chart.yaml n'existe pas encore"
mv "$TREE/services/api/Chart.absent" "$TREE/services/api/Chart.yaml"

rm -rf "$TREE/instances/refus"

# Charts réels des services : refus des valeurs d'instance incohérentes. Valeurs de départ
# fictives et complètes, modifiées par chaque contrôle (yq). Releases `base` (PostgreSQL),
# `suivi` (MLflow) et `ordonnanceur` : aucun nom n'est celui d'une instance réelle
SERVICE_VALUES="$(mktemp)"
trap 'rm -f "$SERVICE_VALUES"' EXIT
cat > "$SERVICE_VALUES" <<'VALUES'
platform:
  namespace: equipe-exemple
  ingressClassName: nginx
  s3: {bucket: donnees-exemple, endpoint: s3.example.org, region: eu-west-3, secretName: s3-services}
  services:
    postgresql: {mode: managed, address: base-rw, storage: 1Gi}
    mlflow: {mode: managed, address: "http://suivi:5000", secretName: admin-suivi, databaseSecret: role-suivi}
    argo-workflows: {mode: managed, version: "3.6", serviceAccount: workflow}
declarations:
  databases: [{name: catalogue, owner: exemple_writer, project: exemple, environment: prod}]
  roles:
    - {name: exemple_writer, access: owner, passwordSecret: exemple-writer, project: exemple}
    - {name: exemple_reader, access: read, passwordSecret: exemple-reader, project: exemple}
VALUES
# Refus attendu d'un chart de service : description, service, release, modification (yq), extrait
service_refuses() {
  local description="$1" service="$2" release="$3" change="$4" expected="$5" output
  if output="$(yq "$change" "$SERVICE_VALUES" | helm template "$release" "$ROOT/services/$service" \
      --dependency-update --namespace equipe-exemple -f - 2>&1)"; then
    echo "ERREUR: $description : accepté à tort" >&2
    failures=$((failures + 1))
  elif [[ "$output" != *"$expected"* ]]; then
    echo "ERREUR: $description : refusé pour une autre raison : $output" >&2
    failures=$((failures + 1))
  else
    echo "-- refusé : $description"
  fi
}
service_refuses "PostgreSQL : adresse autre que son Service d'écriture" postgresql base \
  '.platform.services.postgresql.address = "autre-rw"' "services.postgresql.address : base-rw attendu"
service_refuses "PostgreSQL : rôle sans secret de mot de passe" postgresql base \
  'del(.declarations.roles[0].passwordSecret)' "passwordSecret requis"
service_refuses "PostgreSQL : base au nom réservé à MLflow" postgresql base \
  '.declarations.databases[0].name = "mlflow"' "nom réservé à MLflow"
service_refuses "MLflow sans PostgreSQL managed" mlflow suivi \
  '.platform.services.postgresql.mode = "external"' "seulement avec services.postgresql en managed"
service_refuses "MLflow : adresse autre que son Service" mlflow suivi \
  '.platform.services.mlflow.address = "http://suivi:80"' "services.mlflow.address : http://suivi:5000 attendu"
service_refuses "Argo Workflows : version autre que celle du contrôleur" argo-workflows ordonnanceur \
  '.platform.services.argo-workflows.version = "3.5"' "services.argo-workflows.version : 3.6 attendu"
service_refuses "Argo Workflows : interface à une autre version que le contrôleur" argo-workflows ordonnanceur \
  '.platform.host = "flux.example.org" | .ui.image.tag = "v3.7.0"' "ui.image.tag : version 3.6.x du contrôleur attendue"
# Rendu complet de chaque chart avec les valeurs de départ : aucun refus ne doit les toucher
for pair in postgresql:base mlflow:suivi argo-workflows:ordonnanceur; do
  if helm template "${pair#*:}" "$ROOT/services/${pair%%:*}" --dependency-update \
      --namespace equipe-exemple -f "$SERVICE_VALUES" > /dev/null 2>&1; then
    echo "-- rendu complet : ${pair%%:*}"
  else
    echo "ERREUR: ${pair%%:*} : valeurs fictives complètes refusées" >&2
    failures=$((failures + 1))
  fi
done

# Interface web d'Argo Workflows, rendue seulement avec un hôte : présence des ressources et
# schémas Kubernetes (le rendu de l'instance réelle peut ne pas l'inclure)
UI_RENDER="$(mktemp)"
trap 'rm -f "$SERVICE_VALUES" "$UI_RENDER"' EXIT
if yq '.platform.host = "flux.example.org"' "$SERVICE_VALUES" | helm template ordonnanceur \
    "$ROOT/services/argo-workflows" --dependency-update --namespace equipe-exemple -f - > "$UI_RENDER" 2>&1 \
  && [ "$(yq -N 'select(.metadata.name == "ordonnanceur-argo-workflows-server") | .kind' "$UI_RENDER" | sort | tr '\n' ' ')" \
    = "Deployment Ingress Role RoleBinding Service ServiceAccount " ] \
  && kubeconform -strict -kubernetes-version "${KUBERNETES_VERSION:-1.31.0}" "$UI_RENDER" > /dev/null; then
  echo "-- rendu complet : argo-workflows avec interface web"
else
  echo "ERREUR: argo-workflows : interface web absente ou invalide avec un hôte" >&2
  failures=$((failures + 1))
fi

[ "$failures" -eq 0 ] || exit 1
