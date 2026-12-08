#!/usr/bin/env bash
# Rendu hors ligne de chaque Application ArgoCD du dépôt, comme ArgoCD le ferait, sans
# aucun accès au cluster : `helm template` du chart OCI épinglé avec les fichiers de
# valeurs de ce dépôt (`$values/...`), puis les surcharges `valuesObject`. Rendu aussi du
# chart de l'instance ArgoCD (amorçage).
#
# Vérifications au passage, parce qu'une erreur ici modifierait la production :
# - chaque source de chart a un `releaseName` explicite et une version exacte (X.Y.Z) ;
# - les valeurs viennent uniquement de ce dépôt (référence `values`) ;
# - aucune option de rendu que ce script ne reproduit pas (parameters, values en texte,
#   fileParameters) : le rendu de la CI resterait sinon différent de celui d'ArgoCD ;
# - aucun finaliseur de suppression en cascade hors des Applications de recette.
#
# Sortie : un fichier par Application dans `build/rendered/` (ignoré par git).
#
# Usage : ci/render.sh            (outils requis : helm ≥ 3.8, yq v4)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${RENDER_DIR:-$ROOT/build/rendered}"
PLATFORM_REPO="https://github.com/qbolliet/platform.git"
CASCADE_FINALIZER="resources-finalizer.argocd.argoproj.io"

# Signalement d'une erreur bloquante
fail() {
  echo "ERREUR: $*" >&2
  exit 1
}

# Rendu d'une Application à source de chart
render_application() {
  local file="$1" relative name namespace chart_count chart repo version release
  relative="${file#"$ROOT"/}"
  name="$(yq '.metadata.name' "$file")"
  namespace="$(yq '.spec.destination.namespace' "$file")"

  # Finaliseur de cascade réservé aux Applications de recette (suppression qui nettoie)
  if yq -e ".metadata.finalizers // [] | contains([\"$CASCADE_FINALIZER\"])" "$file" >/dev/null 2>&1; then
    case "$relative" in
      projects/*/recette/*) ;;
      *) fail "$relative : finaliseur de cascade interdit hors recette" ;;
    esac
  fi

  # Application sans chart (ex. application racine, source dossier) : rien à rendre, ses
  # manifestes sont validés directement
  chart_count="$(yq '[(.spec.sources // [.spec.source])[] | select(has("chart"))] | length' "$file")"
  if [ "$chart_count" = "0" ]; then
    echo "-- $relative : source sans chart, rendu sans objet"
    return
  fi
  [ "$chart_count" = "1" ] || fail "$relative : une seule source de chart attendue"

  local selector='(.spec.sources // [.spec.source])[] | select(has("chart"))'
  repo="$(yq "$selector | .repoURL" "$file")"
  chart="$(yq "$selector | .chart" "$file")"
  version="$(yq "$selector | .targetRevision" "$file")"
  release="$(yq "$selector | .helm.releaseName // \"\"" "$file")"

  [ -n "$release" ] || fail "$relative : releaseName requis (noms des ressources)"
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "$relative : version exacte X.Y.Z requise, trouvé '$version'"
  for option in parameters values fileParameters valuesObjectFile; do
    if yq -e "$selector | .helm | has(\"$option\")" "$file" >/dev/null 2>&1; then
      fail "$relative : option helm.$option non reproduite par le rendu de la CI"
    fi
  done

  # Référence `values` : ce dépôt, branche principale
  if yq -e '.spec.sources[]? | select(has("ref"))' "$file" >/dev/null 2>&1; then
    local ref_repo
    ref_repo="$(yq '.spec.sources[] | select(has("ref")) | .repoURL' "$file")"
    [ "$ref_repo" = "$PLATFORM_REPO" ] || fail "$relative : valeurs hors de ce dépôt ($ref_repo)"
  fi

  # Fichiers de valeurs, dans l'ordre, puis surcharges en ligne (prioritaires)
  local -a arguments=()
  local value_file path
  while IFS= read -r value_file; do
    [ -n "$value_file" ] || continue
    case "$value_file" in
      '$values/'*) path="$ROOT/${value_file#\$values/}" ;;
      *) fail "$relative : fichier de valeurs hors de ce dépôt ($value_file)" ;;
    esac
    [ -f "$path" ] || fail "$relative : fichier de valeurs absent ($value_file)"
    arguments+=(-f "$path")
  done < <(yq "$selector | .helm.valueFiles // [] | .[]" "$file")
  if yq -e "$selector | .helm | has(\"valuesObject\")" "$file" >/dev/null 2>&1; then
    yq "$selector | .helm.valuesObject" "$file" > "$OUT/$name.values-object.yaml"
    arguments+=(-f "$OUT/$name.values-object.yaml")
  fi

  echo "-- $relative : $chart $version (release $release, namespace $namespace)"
  helm template "$release" "oci://$repo/$chart" --version "$version" \
    --namespace "$namespace" "${arguments[@]}" > "$OUT/$name.yaml"
}

# Rendu du chart de l'instance ArgoCD
render_bootstrap() {
  local coordinates="$ROOT/bootstrap/argocd/chart.yaml"
  local repository chart version release namespace
  repository="$(yq '.repository' "$coordinates")"
  chart="$(yq '.chart' "$coordinates")"
  version="$(yq '.version' "$coordinates")"
  release="$(yq '.releaseName' "$coordinates")"
  namespace="$(yq '.namespace' "$coordinates")"
  echo "-- bootstrap/argocd : $chart $version (release $release, namespace $namespace)"
  helm template "$release" "$chart" --repo "$repository" --version "$version" \
    --namespace "$namespace" -f "$ROOT/bootstrap/argocd/values.yaml" > "$OUT/bootstrap-argocd.yaml"
}

rm -rf "$OUT"
mkdir -p "$OUT"

# Applications : celles de l'application racine et celles hors racine (recette)
shopt -s nullglob
for file in "$ROOT"/apps/*.yaml "$ROOT"/projects/*/recette/*.yaml "$ROOT"/bootstrap/root-application.yaml; do
  if [ "$(yq '.kind' "$file")" = "Application" ]; then
    render_application "$file"
  fi
done
render_bootstrap

echo "Rendu terminé : $(find "$OUT" -name '*.yaml' ! -name '*.values-object.yaml' | wc -l) fichiers dans ${OUT#"$ROOT"/}"
