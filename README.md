# platform

Déploiement par ArgoCD de projets de données et de leurs services, dans un namespace Kubernetes.
Ce dépôt est le **seul** endroit qui décrit ce qui tourne sur le cluster.

- Un **projet** décrit ce qu'il est dans un dossier copié tel quel dans `projects/`. Il n'a pas à
  utiliser `armature`, ni l'API, ni le portail.
- Une **instance** réunit dans un seul fichier tout ce qui dépend de l'installation : namespace,
  domaine, bucket, registres, services, projets activés.
- Un **chart Helm racine** lit les deux et en déduit les Applications ArgoCD. La CI rend ce même
  chart, sans accès au cluster.

Le dépôt ne contient pas de code applicatif et ne référence que des artefacts publiés : charts et
étiquettes d'image. **Déployer une version, c'est changer une ligne du fichier d'instance.**

## Arborescence

```
instances/<nom>/instance.yaml   tout ce qui distingue une installation d'une autre
projects/<projet>/              copie du dossier deploy/platform/ du projet
├── project.yaml                composants, environnements, bases, rôles, secrets
└── values/                     fichiers de valeurs cités par project.yaml
services/<service>/             services partagés : chart et README de chacun
Chart.yaml, templates/          chart racine : déduit les Applications de l'instance
schemas/                        formats d'un projet et d'une instance (JSON Schema)
bootstrap/                      amorçage, seule étape appliquée à la main
ci/                             scripts de la CI, exécutables en local
ci/fixtures/                    instances et projets fictifs de test
docs/                           runbooks
```

## Ce qui est déployé

Le fichier d'instance le dit. Pour voir ce qui en résulte :

```bash
bash ci/render.sh ssp-cloud
ls build/rendered/ssp-cloud/applications/   # ce que crée l'application racine
ls build/rendered/ssp-cloud/resources/      # ce que crée chaque Application
```

Une Application s'appelle `<projet>-<composant>-<environnement>`, ou `service-<service>`.

### État de l'instance `ssp-cloud` (2026-12-19)

| Élément | État |
|---|---|
| ArgoCD | installé par l'[amorçage](docs/amorcage.md) ; racine `platform` synchronisée automatiquement |
| `service-postgresql` | PostgreSQL 17, synchronisation automatique ; sauvegarde quotidienne et archivage continu sur S3, restauration essayée le 2026-12-19 |
| `service-mlflow` | MLflow 3.17, synchronisation automatique |
| `service-argo-workflows` | contrôleur 3.6, sans interface web, synchronisation automatique |
| `trade-analysis-*` | déclarées, pas encore synchronisées (OutOfSync) |
| autres services | `disabled` |

Catalogues présents : les trois catalogues `demo_*` de `trade-analysis`, recopiés de l'ancien
serveur. Les bases de production et `demo_serving` sont vides. Les anciens services PostgreSQL
et MLflow lancés depuis Onyxia tournent encore. Ils ne sont plus lus par aucun secret de
projet, et leur retrait reste à faire.

## Runbooks

| Besoin | Page |
|---|---|
| Écrire ou lire le dossier d'un projet | [Contrat de projet](docs/contrat-projet.md) |
| Ajouter un projet | [Ajout d'un projet](docs/ajout-projet.md) |
| Réutiliser ce dépôt pour sa propre plateforme | [Nouvelle instance](docs/nouvelle-instance.md) |
| Choisir les services, ou en fournir un de l'extérieur | [Services](services/README.md) |
| Installer ArgoCD et l'application racine | [Amorçage](docs/amorcage.md) |
| Créer les secrets | [Secrets](bootstrap/secrets.md) |
| Contrôler la sauvegarde, restaurer PostgreSQL | [Sauvegarde et restauration](docs/sauvegarde-restauration.md) |
| Déployer une version, la recetter en `demo` | [Montée de version](docs/montee-de-version.md) |
| Revenir en arrière | [Retour arrière](docs/retour-arriere.md) |
| Changer de namespace, de bucket ou d'hébergeur git | [Changement de namespace](docs/changement-namespace.md) |

## Règles

1. **Aucun secret dans git.** Seulement des noms de secrets et de clés.
2. **Une valeur d'instance n'est écrite que dans son fichier.** La CI cherche les autres
   occurrences.
3. **`projects/<projet>/` n'est jamais retouché ici.** Une correction se fait dans le projet,
   puis le dossier est recopié.
4. **Aucune modification du cluster hors ArgoCD**, sauf l'amorçage et la création des secrets.
5. **Tout changement passe par une PR** relue, avec une CI verte.
6. **Aucun finaliseur de suppression en cascade** : supprimer une Application laisse ses
   ressources en place.
7. **Synchronisation manuelle par défaut.** `automatic` se choisit une fois la première
   synchronisation validée.

## CI locale

Les scripts de `ci/` tournent à l'identique en local, sous Linux ou WSL, sans accès au cluster.
Ils téléchargent des charts et des schémas publics.

Outils requis : `helm` ≥ 3.8 (3.22 en CI), `kubeconform`, `yq` v4 (mikefarah), `yamllint` et le
module Python `jsonschema`.

```bash
yamllint --strict .                # style YAML
bash ci/check-secrets.sh           # recherche de valeurs de secrets
bash ci/check-contract.sh          # formats des instances et des projets
bash ci/render.sh                  # rendu de chaque instance → build/rendered/
bash ci/kubeconform.sh             # schémas des ressources rendues
bash ci/check-fixtures.sh          # refus attendus, fragments transmis à l'API
bash ci/check-instance-values.sh   # valeurs d'instance hors de leur fichier
```
