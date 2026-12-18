#!/usr/bin/env bash
# Rendu hors ligne de chaque instance, comme ArgoCD le ferait, sans aucun accès au cluster :
# 1. chart racine : Applications des services et des projets, projet ArgoCD, racine ;
# 2. chaque Application : `helm template` du chart épinglé avec ses fichiers de valeurs, puis
#    ses valeurs d'instance (`valuesObject`) ;
# 3. chart de l'instance ArgoCD (amorçage).
#
# Les instances fictives de `ci/fixtures/` sont rendues dans une copie du dépôt, pour que leurs
# projets d'exemple restent hors de portée d'ArgoCD.
#
# Vérifications au passage, parce qu'une erreur ici modifierait la production :
# - `releaseName` explicite et version exacte (X.Y.Z) sur chaque source de chart ;
# - aucune option de rendu que ce script ne reproduit pas : le rendu de la CI différerait sinon
#   de celui d'ArgoCD ;
# - aucun finaliseur de suppression en cascade : supprimer une Application ne doit jamais
#   supprimer ses ressources ;
# - aucune ressource produite par deux Applications d'une même instance.
#
# Sortie : `build/rendered/<instance>/` (ignoré par git), avec `applications/` (ce que crée la
# racine), `resources/` (ce que crée chaque Application) et `bootstrap/` (amorçage).
#
# Usage : ci/render.sh [instance…]   (défaut : toutes ; outils requis : helm ≥ 3.8, yq v4)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${RENDER_DIR:-$ROOT/build/rendered}"
FIXTURES="$ROOT/ci/fixtures"
FIXTURE_TREE="$ROOT/build/fixtures"
CASCADE_FINALIZER="resources-finalizer.argocd.argoproj.io"

# Signalement d'une erreur bloquante
fail() {
  echo "ERREUR: $*" >&2
  exit 1
}

# Registre de charts de la première instance réelle : source des charts réels cités par une
# instance fictive, dont le registre n'existe pas
real_registry() {
  local files=("$ROOT"/instances/*/instance.yaml)
  yq '.registries.charts.default.url' "${files[0]}"
}

# Rendu d'un chart : release, adresse du registre, chart, version, namespace, puis arguments
# de valeurs
render_chart() {
  local release="$1" repository="$2" chart="$3" version="$4" namespace="$5" fixture="$6"
  shift 6
  if [ "$fixture" = "true" ]; then
    if [ -d "$FIXTURES/charts/$chart" ]; then
      [ "$(yq '.version' "$FIXTURES/charts/$chart/Chart.yaml")" = "$version" ] \
        || fail "$chart : version $version absente de ci/fixtures/charts"
      helm template "$release" "$FIXTURES/charts/$chart" --namespace "$namespace" "$@"
      return
    fi
    repository="$(real_registry)"
  fi
  case "$repository" in
    https://*) helm template "$release" "$chart" --repo "$repository" --version "$version" --namespace "$namespace" "$@" ;;
    *) helm template "$release" "oci://$repository/$chart" --version "$version" --namespace "$namespace" "$@" ;;
  esac
}

# Rendu des ressources d'une Application : fichier, dépôt de référence, sortie, instance fictive
render_application() {
  local file="$1" tree="$2" target="$3" fixture="$4"
  local name namespace selector release git_url
  name="$(yq '.metadata.name' "$file")"
  namespace="$(yq '.spec.destination.namespace' "$file")"
  selector='(.spec.sources // [.spec.source])[] | select(has("ref") | not)'

  [ "$(yq '.metadata.finalizers // [] | length' "$file")" = "0" ] \
    || fail "$name : finaliseur interdit ($CASCADE_FINALIZER supprimerait les ressources)"
  [ "$(yq "[$selector] | length" "$file")" = "1" ] || fail "$name : une seule source de chart attendue"
  local option
  while IFS= read -r option; do
    case "$option" in
      releaseName|valueFiles|valuesObject) ;;
      *) fail "$name : option helm.$option non reproduite par le rendu de la CI" ;;
    esac
  done < <(yq "$selector | .helm | keys | .[]" "$file")
  release="$(yq "$selector | .helm.releaseName // \"\"" "$file")"
  [ -n "$release" ] || fail "$name : releaseName requis (noms des ressources)"

  # Fichiers de valeurs, dans l'ordre, puis valeurs d'instance (prioritaires)
  local -a arguments=()
  local value_file
  while IFS= read -r value_file; do
    [ -n "$value_file" ] || continue
    [ -f "$tree/${value_file#\$values/}" ] || fail "$name : fichier de valeurs absent ($value_file)"
    arguments+=(-f "$tree/${value_file#\$values/}")
  done < <(yq "$selector | .helm.valueFiles // [] | .[]" "$file")
  mkdir -p "$target/values"
  yq "$selector | .helm.valuesObject // {}" "$file" > "$target/values/$name.yaml"
  arguments+=(-f "$target/values/$name.yaml")

  if yq -e "$selector | has(\"chart\")" "$file" >/dev/null 2>&1; then
    local repository chart version
    repository="$(yq "$selector | .repoURL" "$file")"
    chart="$(yq "$selector | .chart" "$file")"
    version="$(yq "$selector | .targetRevision" "$file")"
    [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "$name : version exacte X.Y.Z requise, trouvé '$version'"
    echo "   $name : $chart $version (release $release)"
    render_chart "$release" "$repository" "$chart" "$version" "$namespace" "$fixture" "${arguments[@]}" \
      > "$target/resources/$name.yaml"
  else
    # Service de la plateforme : chart d'un dossier de ce dépôt
    local path
    path="$(yq "$selector | .path" "$file")"
    echo "   $name : $path (release $release)"
    # Dépendances du chart récupérées à part, messages de Helm sur la sortie d'erreur : avec
    # `--dependency-update`, ils se mêlaient aux manifestes du fichier rendu, où ils formaient
    # un document qui n'est pas une ressource (`build` exige un dépôt déclaré par `helm repo
    # add`, `update` accepte l'adresse du chart)
    helm dependency update "$tree/$path" >&2
    helm template "$release" "$tree/$path" --namespace "$namespace" "${arguments[@]}" \
      > "$target/resources/$name.yaml"
  fi
}

# Refus d'une ressource produite par deux Applications : elles se l'arracheraient sans fin
check_unique_resources() {
  local target="$1" duplicates
  duplicates="$(for file in "$target"/resources/*.yaml; do
    yq -N 'select(. != null) | .kind + "/" + .metadata.name' "$file" | sort -u
  done | sort | uniq -d)"
  [ -z "$duplicates" ] || fail "ressources produites par plusieurs Applications : ${duplicates//$'\n'/, }"
}

# Rendu complet d'une instance : nom, dossier du dépôt (ou de sa copie de test), fictive ou non
render_instance() {
  local instance="$1" tree="$2" fixture="$3" target="$OUT/$1" file namespace coordinates
  echo "-- instance $instance"
  mkdir -p "$target/applications" "$target/resources" "$target/bootstrap"

  helm template platform "$tree" --set "instance=$instance" > "$target/platform.yaml"
  (cd "$target/applications" && yq -s '.metadata.name' "$target/platform.yaml")
  for file in "$target"/applications/*.yml; do
    mv "$file" "${file%.yml}.yaml"
    render_application "${file%.yml}.yaml" "$tree" "$target" "$fixture"
  done
  rm "$target/platform.yaml"
  check_unique_resources "$target"

  # Amorçage : projet et racine, puis chart d'ArgoCD
  helm template platform "$tree" --set "instance=$instance,bootstrap=true" > "$target/bootstrap/root.yaml"
  coordinates="$ROOT/bootstrap/argocd/chart.yaml"
  namespace="$(yq '.namespace' "$tree/instances/$instance/instance.yaml")"
  INSTANCES_DIR="$tree/instances" bash "$ROOT/bootstrap/argocd/instance-values.sh" "$instance" > "$target/values/argocd.yaml"
  helm template "$(yq '.releaseName' "$coordinates")" "$(yq '.chart' "$coordinates")" \
    --repo "$(yq '.repository' "$coordinates")" --version "$(yq '.version' "$coordinates")" \
    --namespace "$namespace" -f "$ROOT/bootstrap/argocd/values.yaml" -f "$target/values/argocd.yaml" \
    > "$target/bootstrap/argocd.yaml"
}

# Copie du dépôt complétée par les données de test
prepare_fixtures() {
  rm -rf "$FIXTURE_TREE"
  mkdir -p "$FIXTURE_TREE/instances"
  cp -r "$ROOT"/{Chart.yaml,values.yaml,values.schema.json,.helmignore,templates,projects,services} "$FIXTURE_TREE/"
  cp -r "$FIXTURES"/instances/. "$FIXTURE_TREE/instances/"
  cp -r "$FIXTURES"/projects/. "$FIXTURE_TREE/projects/"
  # Chart de remplacement pour chaque service : son contenu montre ce que la plateforme transmet
  local directory
  for directory in "$FIXTURE_TREE"/services/*/; do
    rm -rf "$directory"
    cp -r "$FIXTURES/service" "${directory%/}"
  done
}

shopt -s nullglob
selected=("$@")
wanted() {
  [ "${#selected[@]}" -eq 0 ] || [[ " ${selected[*]} " == *" $1 "* ]]
}

rm -rf "$OUT"
mkdir -p "$OUT"
prepare_fixtures
count=0
for directory in "$ROOT"/instances/*/; do
  name="$(basename "$directory")"
  [ ! -d "$FIXTURES/instances/$name" ] || fail "instance $name : nom déjà pris par une instance fictive"
  if wanted "$name"; then render_instance "$name" "$ROOT" false; count=$((count + 1)); fi
done
for directory in "$FIXTURE_TREE"/instances/*/; do
  name="$(basename "$directory")"
  if wanted "$name"; then render_instance "$name" "$FIXTURE_TREE" true; count=$((count + 1)); fi
done
[ "$count" -gt 0 ] || fail "aucune instance à rendre (${selected[*]:-instances/ vide})"

echo "Rendu terminé : $count instance(s) dans ${OUT#"$ROOT"/}"
