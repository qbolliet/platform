# MLflow

## État actuel : service Onyxia

| Élément | Valeur |
|---|---|
| Release | `mlflow-284750`, chart `mlflow-3.1.6` (`inseefrlab/helm-charts-automation`) |
| Image | `inseefrlab/mlflow:v3.15.1`, Service `mlflow-284750:80` |
| Secret lu par les projets | `trade-mlflow-credentials` (`MLFLOW_TRACKING_URI` = URL **interne** `http://mlflow-284750`, `MLFLOW_TRACKING_USERNAME`, `MLFLOW_TRACKING_PASSWORD`), créé à la main |
| Secret de découverte | `discoverable-mlflow-284750` (URL externe) : non utilisé par le pipeline |
| Expériences de trade-analysis | préfixées par le projet ; noms inchangés par le découpage |

## Cible (P-02)

Un serveur MLflow partagé, chart épinglé, déclaré ici et synchronisé par ArgoCD
(`automated` + `selfHeal`). Métadonnées dans une base `mlflow` du cluster PostgreSQL
partagé, artefacts sur S3. Chaque projet garde ses propres noms d'expériences. Les runs sont
migrés avec leur base, puis comparés avant et après.
