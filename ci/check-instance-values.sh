#!/usr/bin/env bash
# Recherche des valeurs d'une instance hors de son fichier : namespace, domaine, bucket,
# registres, dépôt git, adresses et secrets des services. Une seule copie oubliée, et changer
# de namespace redevient une chasse aux occurrences.
#
# Les valeurs cherchées sont lues dans chaque `instances/*/instance.yaml` : aucune n'est
# écrite ici. Deux recherches :
# 1. dans les fichiers du dépôt (suivis, ou nouveaux et non ignorés) ;
# 2. dans les rendus des instances fictives, s'ils existent : une valeur réelle y montrerait
#    qu'un projet ne reçoit pas tout de l'instance.
#
# Usage : ci/check-instance-values.sh   (après ci/render.sh pour la seconde recherche ; outil
#         requis : yq v4)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RENDERED="${RENDER_DIR:-$ROOT/build/rendered}"
cd "$ROOT"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
findings=0

# Valeurs propres à l'instance, une par ligne. Pour le dépôt git, son adresse sans protocole
# ni nom de dépôt : elle couvre les autres dépôts du même compte.
instance_values() {
  yq '[
    .namespace, .domain, .s3.bucket, .s3.secretName, .registries.charts[].url, .registries.images[],
    (.git.url | sub("^https://", "") | sub("/[^/]+$", "")),
    (.services[] | select(.mode != "disabled") | (.address, .secretName, .databaseSecret))
  ] | map(select(. != null)) | unique | .[]' "$1"
}

shopt -s nullglob
for instance in instances/*/instance.yaml; do
  instance_values "$instance" >> "$WORK/rendered-values"
  yq '.s3.endpoint' "$instance" >> "$WORK/endpoints"
done
[ -s "$WORK/rendered-values" ] || { echo "ERREUR: aucune instance dans instances/" >&2; exit 1; }
cat "$WORK/rendered-values" "$WORK/endpoints" > "$WORK/values"

while IFS= read -r file; do
  [ -f "$file" ] || continue
  # Seuls fichiers admis
  case "$file" in instances/*/instance.yaml) continue ;; esac
  if grep -InFf "$WORK/values" "$file" | cut -c1-160 | sed "s|^|VALEUR D'INSTANCE? $file:|" >&2; then
    findings=$((findings + 1))
  fi
done < <(git ls-files --cached --others --exclude-standard | sort -u)

# Le point d'accès S3 n'est pas cherché dans les rendus : un chart peut l'embarquer comme
# valeur de repli, remplacée à l'exécution par celle de l'instance
for directory in ci/fixtures/instances/*/; do
  rendered="$RENDERED/$(basename "$directory")"
  [ -d "$rendered" ] || continue
  if grep -rnFf "$WORK/rendered-values" "$rendered" | cut -c1-200 | sed "s|^$ROOT/|VALEUR D'INSTANCE? |" >&2; then
    findings=$((findings + 1))
  fi
done

if [ "$findings" -gt 0 ]; then
  echo "Valeurs d'instance hors de leur fichier : $findings fichier(s) ou rendu(s)" >&2
  exit 1
fi
echo "Valeurs d'instance : aucune hors de son fichier"
