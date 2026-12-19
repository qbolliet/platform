#!/usr/bin/env bash
# Recherche de valeurs de secrets dans les fichiers du dépôt (suivis, ou nouveaux et non
# ignorés). Aucun secret ne doit être versionné : ce dépôt ne porte que des NOMS de
# secrets et de clés, des références et des marqueurs `<…>`.
#
# Contrôles :
# 1. fichier d'environnement (`.env`, `*.env`, `*.env.*`) présent dans le dépôt ;
# 2. ressource `Secret` portant `data` ou `stringData` ;
# 3. clé sensible (mot de passe, jeton, clé secrète, clé d'API…) suivie d'une valeur
#    littérale. Valeurs admises : vide, marqueur `<…>`, points de suspension `…`,
#    expansion shell `$…`, substitution de processus `<(…)` (valeur lue d'une commande, sans
#    passer par l'écran), référence en ligne `{…}`, nom de clé en majuscules (référence à la
#    clé d'un secret), booléen ;
# 4. chaîne longue d'allure base64 (≥ 32 caractères, majuscules, minuscules et chiffres
#    mêlés), hors URL et condensats `sha256:` ; un condensat git (hexadécimal minuscule)
#    n'est pas visé.
#
# Usage : ci/check-secrets.sh [racine]   (code de sortie 1 au premier constat)
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
cd "$ROOT"

findings=0
# Signalement d'un constat, sans recopier la valeur (seule la position est donnée)
report() {
  echo "SECRET? $1" >&2
  findings=$((findings + 1))
}

# Fichiers examinés : suivis par git, et nouveaux fichiers non ignorés
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  mapfile -t files < <(git ls-files --cached --others --exclude-standard | sort -u)
else
  mapfile -t files < <(find . -type f ! -path './.git/*' ! -path './build/*' | sed 's|^\./||' | sort)
fi

# Clés sensibles en majuscules (variables d'environnement) et en minuscules (valeurs Helm)
upper_key='[A-Z0-9_]*(PASSWORD|PASSWD|SECRET|TOKEN|_KEY|PRIVATE)[A-Z0-9_]*'
lower_key='(password|passwd|token|secret|apiKey|api_key|admin\.password|secretKey|privateKey)'
# Valeur admise après retrait des guillemets
allowed_value='^($|<[^>]*>|<\(.*|.*….*|\$.*|\{.*|[A-Z][A-Z0-9_]*|true|false|null)$'

for file in "${files[@]}"; do
  [ -f "$file" ] || continue
  base="$(basename "$file")"

  # 1. Fichiers d'environnement
  if [[ "$base" =~ ^\.env($|\.) || "$base" =~ \.env$ || "$base" =~ \.env\. ]]; then
    report "$file : fichier d'environnement versionné"
    continue
  fi

  # Fichiers binaires ignorés
  grep -Iq . "$file" 2>/dev/null || continue

  # 2. Secret Kubernetes avec données
  case "$file" in
    *.yaml|*.yml)
      if [ "$(yq ea '[select(.kind == "Secret" and (has("data") or has("stringData")))] | length' "$file" 2>/dev/null || echo 0)" != "0" ]; then
        report "$file : ressource Secret avec data/stringData"
      fi
      ;;
  esac

  # 3. Clés sensibles suivies d'une valeur littérale (`clé: valeur`, `CLÉ=valeur`)
  line_number=0
  while IFS= read -r line || [ -n "$line" ]; do
    line_number=$((line_number + 1))
    candidate=""
    if [[ "$line" =~ (^|[^A-Za-z0-9_])($upper_key)[\"\']?[[:space:]]*[:=][[:space:]]*([^[:space:]#,|\`].*)?$ ]]; then
      candidate="${BASH_REMATCH[4]}"
    elif [[ "$line" =~ ^[[:space:]]*-?[[:space:]]*[\"\']?$lower_key[\"\']?[[:space:]]*:[[:space:]]*([^#]*)$ ]]; then
      candidate="${BASH_REMATCH[2]}"
    else
      continue
    fi
    # Fin de valeur : avant un commentaire, une virgule de flux YAML ou un espace
    value="${candidate%%[[:space:]]#*}"
    value="${value%%[,\`|]*}"
    value="${value%"${value##*[![:space:]]}"}"
    # Retrait des guillemets englobants
    value="${value#[\"\']}"
    value="${value%[\"\']}"
    if ! [[ "$value" =~ $allowed_value ]]; then
      report "$file:$line_number : valeur littérale pour une clé sensible"
    fi
  done < "$file"

  # 4. Chaînes d'allure base64, hors URL et condensats
  while IFS=: read -r line_number token; do
    if [[ "$token" =~ [A-Z] && "$token" =~ [a-z] && "$token" =~ [0-9] ]]; then
      report "$file:$line_number : chaîne d'allure base64"
    fi
  done < <(sed -E 's#[a-z]+://[^[:space:]"'"'"')]*##g; s#sha256:[0-9a-f]{64}##g' "$file" \
    | grep -noE '[A-Za-z0-9+/]{32,}={0,2}' || true)
done

if [ "$findings" -gt 0 ]; then
  echo "Recherche de secrets : $findings constat(s)" >&2
  exit 1
fi
echo "Recherche de secrets : aucun constat (${#files[@]} fichiers)"
