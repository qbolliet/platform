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
supprimer après le changement du mot de passe. Les secrets des services fournis de l'extérieur
sont nommés dans le fichier d'instance.

## Vérification (noms de clés seulement, jamais de valeur)

```bash
for s in $(yq '.secrets[].name' projects/$PROJET/project.yaml); do
  printf '%-32s ' "$s"
  kubectl get secret "$s" -n "$NS" -o go-template='{{range $k, $v := .data}}{{$k}} {{end}}{{"\n"}}' 2>/dev/null \
    || echo "ABSENT"
done
```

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
| `trade-postgres-credentials` | service PostgreSQL ; son secret est nommé dans le fichier d'instance |
| `trade-s3-credentials` | clés permanentes d'un compte de service du stockage objet |
| `trade-mlflow-credentials` | adresse **interne** du service MLflow (fichier d'instance) et ses identifiants |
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
