#!/usr/bin/env bash
# Vérifications sur les instances fictives, après `ci/render.sh` :
# 1. l'API reçoit les catalogues des seuls projets qui en déclarent, avec le secret de lecture
#    choisi par le projet ;
# 2. le chart racine refuse les déclarations dangereuses ou incomplètes. Un refus qui cesse de
#    fonctionner ne se verrait dans aucun rendu réussi.
#
# Usage : ci/check-fixtures.sh   (après ci/render.sh ; outils requis : helm, yq v4)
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
[ "$failures" -eq 0 ] || exit 1
