# Services partagés

Chaque service s'active dans le fichier d'instance, sous `services`. Aucun n'est obligatoire :
une instance peut n'en avoir aucun.

| Mode | Effet | À renseigner |
|---|---|---|
| `managed` | la plateforme le déploie depuis `services/<nom>/`, par l'Application `service-<nom>` | `host` s'il est exposé, `sync` |
| `external` | il existe hors de ce dépôt ; la plateforme en transmet seulement les coordonnées | `address`, `secretName` ou `version` |
| `disabled` | il n'existe pas ; un composant qui l'exige fait échouer le rendu | — |

Charts écrits : `postgresql`, `mlflow` et `argo-workflows`. Pour les autres, `managed` échoue au
rendu, avec un message explicite, tant que `services/<nom>/Chart.yaml` n'existe pas.

## Choisir

| Service | Utile quand | Sinon |
|---|---|---|
| [`postgresql`](postgresql/README.md) | un projet déclare des bases (catalogues DuckLake) | `disabled` |
| [`mlflow`](mlflow/README.md) | un projet suit ses calculs ou ses modèles | `disabled` |
| [`argo-workflows`](argo-workflows/README.md) | un projet a des exécutions planifiées | `disabled` |
| [`external-secrets`](external-secrets/README.md) | les secrets viennent d'un coffre | `disabled` : secrets créés à la main |
| [`api`](api/README.md) | des projets exposent leurs résultats en GraphQL | `disabled` : chaque projet garde son propre frontend |
| [`portal`](portal/README.md) | un site commun présente plusieurs projets | `disabled` |

Un service fourni par l'organisation, ou lancé depuis Onyxia, se déclare `external`.

## Écrire le chart d'un service

Le chart se place dans `services/<nom>/`. Il reçoit deux blocs de valeurs et ne dépend de rien
d'autre :

- `platform` : `namespace`, `host` (nom d'hôte complet), `ingressClassName`, `s3`, `registries`
  et `services` (coordonnées des autres services) ;
- `declarations` : ce que les projets **activés** demandent à ce service.

| Service | Contenu de `declarations` |
|---|---|
| `postgresql` | `databases` (nom, propriétaire, projet, environnement) et `roles` |
| `external-secrets` | `secrets` (nom, clés, projet) |
| `api` | `catalogs`, des seuls projets qui en déclarent |

L'instance fictive `autre-hebergeur` montre ces valeurs, après `bash ci/render.sh`, dans
`build/rendered/autre-hebergeur/resources/service-*.yaml`.
