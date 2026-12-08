# Services partagés

Les services **avec état** du namespace (PostgreSQL, MLflow, contrôleur Argo Workflows) sont
encore des services lancés depuis l'interface d'Onyxia. Ce dépôt ne les déclare pas : il les
**référence** seulement, par les noms des secrets que lisent les projets.

Ils passent sous ce dépôt en **P-02**, après la bascule de la production (R-12), la
surveillance (M-07) et le retrait de la démonstration (K-17b). Les anciens services ne
s'arrêtent qu'après une semaine de surveillance sur les nouveaux (M-10).

| Service | État actuel | Dossier | Cible (P-02) |
|---|---|---|---|
| PostgreSQL | release Onyxia `postgresql-cnpg-82431` (opérateur CloudNativePG) | [`postgresql/`](postgresql/README.md) | `Cluster` CloudNativePG partagé, rôles et bases gérés, sauvegardes S3 |
| MLflow | release Onyxia `mlflow-284750` | [`mlflow/`](mlflow/README.md) | serveur partagé, métadonnées dans PostgreSQL, artefacts sur S3 |
| Argo Workflows | release Onyxia `argo-workflows-470615` (contrôleur namespacé) | [`argo-workflows/`](argo-workflows/README.md) | contrôleur namespacé, chart épinglé |

Aucun manifeste actif ici : chaque dossier ne contient qu'un README.

Relevé du 2026-10-29 (lecture seule) ; versions à relever de nouveau sur le cluster au
moment de P-02.
