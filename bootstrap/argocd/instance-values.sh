#!/usr/bin/env bash
# Valeurs du chart ArgoCD propres à une instance, tirées de son fichier : nom d'hôte, classe
# d'Ingress, origines admises par la NetworkPolicy, registres de charts. À ajouter après
# `values.yaml`, qui porte les valeurs communes. La sortie n'est pas versionnée : la recopier
# répéterait les valeurs d'instance.
#
# Usage : bash bootstrap/argocd/instance-values.sh <instance> > <fichier>
#         (INSTANCES_DIR remplace le dossier des instances, pour la CI ; outil requis : yq v4)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
NAME="${1:?Usage : instance-values.sh <instance>}"
INSTANCE="${INSTANCES_DIR:-$ROOT/instances}/$NAME/instance.yaml"
[ -f "$INSTANCE" ] || { echo "ERREUR: $INSTANCE absent" >&2; exit 1; }

# Nom d'hôte de l'interface, d'après le modèle de l'instance
HOST="$(yq '.hostPattern' "$INSTANCE")"
HOST="${HOST//'${namespace}'/$(yq '.namespace' "$INSTANCE")}"
HOST="${HOST//'${domain}'/$(yq '.domain' "$INSTANCE")}"
HOST="${HOST//'${name}'/$(yq '.argocd.host' "$INSTANCE")}"
export HOST

# Origines admises jusqu'à l'interface : sans elles, la NetworkPolicy du chart n'ouvre ArgoCD
# qu'aux pods du namespace, et l'Ingress reste sans réponse. Registres déclarés sans
# identifiants : ils sont publics. ArgoCD exige `enableOCI` pour tirer un chart d'un registre
# OCI (adresse sans `https://`). Contrôleur d'Ingress sans publication d'adresse
# (`ingress.publishesStatus: false`) : Ingress tenu pour sain sans elle, sinon ArgoCD le
# laisse en « Progressing » sans fin.
export INGRESS_HEALTH='hs = {}
hs.status = "Healthy"
hs.message = "Adresse non publiée par le contrôleur d'"'"'Ingress de l'"'"'instance"
return hs'
yq '{
  "ingress": {"ingressClassName": .ingress.className, "hostname": strenv(HOST)},
  "security": {"networkPolicy": {"from": (.ingress.allowFrom // [])}},
  "argo-cd": {
    "global": {"domain": strenv(HOST)},
    "configs": {
      "repositories": (
        [.registries.charts[] | {"key": .name, "value": {
          "name": .name, "type": "helm", "url": .url,
          "enableOCI": (.url | test("^https://") | not | tostring)
        }}] | from_entries),
      "cm": (
        [{"key": "resource.customizations.health.networking.k8s.io_Ingress",
          "value": strenv(INGRESS_HEALTH), "keep": (.ingress.publishesStatus == false)}]
        | map(select(.keep) | del(.keep)) | from_entries)
    }
  }
}' "$INSTANCE"
