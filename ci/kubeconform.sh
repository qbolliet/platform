#!/usr/bin/env bash
# Validation des schémas, sans accès au cluster : rendus de `ci/render.sh` et manifestes du
# dépôt (Applications, AppProject, brouillons External Secrets), en mode strict (champ
# inconnu = erreur).
#
# Schémas : Kubernetes à une version fixée, et CRD (ArgoCD et Argo Workflows `argoproj.io`,
# CloudNativePG `postgresql.cnpg.io`, External Secrets `external-secrets.io`) tirées du
# catalogue datreeio/CRDs-catalog à des commits épinglés, pour un résultat reproductible.
# Les ressources d'Argo Workflows sont validées contre les schémas de la version 3.6, celle
# du contrôleur du namespace : les schémas récents du catalogue (Argo ≥ 4) refusent le
# champ `synchronization.mutex`, encore valide en 3.6. Ils sont téléchargés dans
# `build/schemas/`, consulté en premier ; les autres types passent au catalogue récent.
#
# Usage : ci/kubeconform.sh       (après ci/render.sh ; outils requis : kubeconform, curl)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RENDERED="${RENDER_DIR:-$ROOT/build/rendered}"
LOCAL_SCHEMAS="$ROOT/build/schemas"
# Version de Kubernetes des schémas de base
KUBERNETES_VERSION="${KUBERNETES_VERSION:-1.31.0}"
# Commit du catalogue des schémas de CRD (2026-12-06)
CRDS_CATALOG_REF="b47880ea17febcd167ee477066b2dee882a5c37a"
CRDS_SCHEMAS="https://raw.githubusercontent.com/datreeio/CRDs-catalog/${CRDS_CATALOG_REF}/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json"
# Commit du catalogue aux CRD d'Argo Workflows v3.6.0 (2024-11-20)
ARGO_WORKFLOWS_REF="835b0c1e8d4112dd59617930f078aceb64003adf"
ARGO_WORKFLOWS_KINDS=(workflow workflowtemplate cronworkflow)

[ -d "$RENDERED" ] || { echo "ERREUR: rendus absents, lancer ci/render.sh d'abord" >&2; exit 1; }

cd "$ROOT"

# Schémas d'Argo Workflows à la version du contrôleur
mkdir -p "$LOCAL_SCHEMAS/argoproj.io"
for kind in "${ARGO_WORKFLOWS_KINDS[@]}"; do
  curl -sSfL -o "$LOCAL_SCHEMAS/argoproj.io/${kind}_v1alpha1.json" \
    "https://raw.githubusercontent.com/datreeio/CRDs-catalog/${ARGO_WORKFLOWS_REF}/argoproj.io/${kind}_v1alpha1.json"
done

# Manifestes du dépôt : tout YAML hors fichiers de valeurs et coordonnées de chart
mapfile -t manifests < <(find bootstrap apps projects services -name '*.yaml' \
  ! -name 'values*.yaml' ! -path 'bootstrap/argocd/*' 2>/dev/null | sort)
# Rendus (hors surcharges `valuesObject` extraites, qui ne sont pas des manifestes)
mapfile -t rendered < <(find "$RENDERED" -name '*.yaml' ! -name '*.values-object.yaml' | sort)

kubeconform -strict -summary -output text \
  -kubernetes-version "$KUBERNETES_VERSION" \
  -schema-location default \
  -schema-location "$LOCAL_SCHEMAS/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json" \
  -schema-location "$CRDS_SCHEMAS" \
  "${manifests[@]}" "${rendered[@]}"
