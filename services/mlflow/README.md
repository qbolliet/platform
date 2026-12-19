# MLflow

Suivi des calculs et registre de modèles. Un serveur unique pour tous les projets, déployé par
l'Application `service-mlflow`, sans état propre : métadonnées dans les bases `mlflow` et
`mlflow_auth` du PostgreSQL de la plateforme, artefacts dans `s3://<bucket>/<artifactsPrefix>`.
Chaque projet préfixe ses expériences par son nom.

Chart écrit ici, sans dépendance : les charts publiés tirent au hasard la clé de session à
chaque rendu, ce qui la changerait à chaque synchronisation d'ArgoCD.

## Ce que le chart crée

| Ressource | Rôle |
|---|---|
| `Deployment` | image officielle `ghcr.io/mlflow/mlflow`, variante `full`, épinglée par condensat ; application `basic-auth` ; artefacts servis par le serveur (`--serve-artifacts`) |
| `Service` (nom de la release, port `port`) | adresse interne transmise aux projets ; le chart refuse de se rendre si `services.mlflow.address` dit autre chose |
| `Ingress` | interface web, si `services.mlflow.host` est renseigné |

Exige `services.postgresql` en `managed` : c'est lui qui crée le rôle `mlflow` et ses deux bases.

Exécuteur de tâches du serveur désactivé (`MLFLOW_SERVER_ENABLE_JOB_EXECUTION=false`). Il ne sert
qu'aux fonctions GenAI : évaluateurs, optimisation de prompts, `genai.evaluate` côté serveur.
Actif, il lance sept processus d'environ 250 Mi chacun. Le conteneur dépasse alors sa limite
mémoire dès la première requête. Le réactiver suppose de relever `resources.limits.memory`
d'environ 2 Gi.

## Valeurs du fichier d'instance

| Champ | Contenu |
|---|---|
| `services.mlflow.address` | `http://<release>:<port>` |
| `services.mlflow.host` | nom court de l'interface web (facultatif) |
| `services.mlflow.secretName` | compte administrateur et clé de session : clés `username`, `password`, `flask-secret-key` |
| `services.mlflow.databaseSecret` | rôle PostgreSQL `mlflow` (`kubernetes.io/basic-auth`) |
| `s3.secretName` | clés S3 des artefacts (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`) |

Le compte administrateur n'est créé qu'au premier démarrage, sur une base de comptes vide :
changer ensuite `password` dans le secret ne change pas le mot de passe dans MLflow (API
`update-password`).

## Côté projets

Chaque projet lit l'adresse et des identifiants dans son propre secret (`MLFLOW_TRACKING_URI`,
`MLFLOW_TRACKING_USERNAME`, `MLFLOW_TRACKING_PASSWORD`) : voir
[`bootstrap/secrets.md`](../../bootstrap/secrets.md). Le client n'a besoin d'aucune clé S3 : le
serveur reçoit et sert les artefacts.

Les anciens runs du service Onyxia ne sont pas repris.
