#!/usr/bin/env bash
# Conformité des fichiers d'instance et de projet à leurs schémas (`schemas/`), y compris ceux
# des données de test. Un champ mal orthographié échoue ici, au lieu d'être ignoré au rendu.
#
# Usage : ci/check-contract.sh   (outils requis : yq v4, module Python jsonschema)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
failures=0

# Validation d'un fichier YAML, converti en JSON pour l'outil de validation
validate() {
  local schema="$1" file="$2"
  yq -o json '.' "$file" > "$WORK/document.json"
  if python3 -W ignore -m jsonschema -i "$WORK/document.json" "$schema" 2> "$WORK/errors"; then
    echo "-- $file : conforme"
  else
    echo "ERREUR: $file : non conforme à $schema" >&2
    cat "$WORK/errors" >&2
    failures=$((failures + 1))
  fi
}

shopt -s nullglob
for file in instances/*/instance.yaml ci/fixtures/instances/*/instance.yaml; do
  validate schemas/instance.schema.json "$file"
done
for directory in projects/*/ ci/fixtures/projects/*/; do
  if [ -f "${directory}project.yaml" ]; then
    validate schemas/project.schema.json "${directory}project.yaml"
  else
    echo "ERREUR: ${directory} : project.yaml absent" >&2
    failures=$((failures + 1))
  fi
done

[ "$failures" -eq 0 ] || exit 1
