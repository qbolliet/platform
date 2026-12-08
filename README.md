# platform

État désiré du namespace Onyxia `user-qbollietdgddi` (SSP Cloud), réconcilié par ArgoCD.

Ce dépôt est le **seul** endroit qui décrit ce qui tourne sur le cluster. Il ne contient pas
de code applicatif, seulement du YAML et quelques scripts de CI. Il ne référence que des
artefacts **publiés** (charts OCI, étiquettes d'image), jamais un chemin d'un autre dépôt.

Les projets publient leurs images et leurs charts. **Déployer**, c'est modifier une ligne de
ce dépôt : version du chart, étiquette d'image.

| Couche | Contenu | Où |
|---|---|---|
| Plateforme | instance ArgoCD ; plus tard PostgreSQL (CloudNativePG), MLflow, contrôleur Argo Workflows, frontend unifié | `bootstrap/`, `services/` |
| Backend d'un projet | WorkflowTemplate, CronWorkflow, pré-vol (chart publié par le projet) | `apps/`, `projects/<projet>/` |
| Frontend d'un projet | Superset, sa configuration, import du tableau de bord | `apps/`, `projects/<projet>/` |

## Ce qui est déclaré

| Application | Chart | Release | Valeurs | Synchronisation |
|---|---|---|---|---|
| `apps` (racine) | dossier `apps/` de ce dépôt | — | — | automatique, sans élagage |
| `trade-analysis-pipeline` | `ghcr.io/qbolliet/charts/trade-analysis-pipeline` **0.1.0** | `trade` (release Helm actuelle) | `projects/trade-analysis/values-pipeline-cloud.yaml`, image `<TAG>` | **manuelle** jusqu'à la bascule |
| `trade-analysis-dashboard` | `ghcr.io/qbolliet/charts/trade-analysis-dashboard` **0.1.0** | `trade-dashboard` | `projects/trade-analysis/values-dashboard-cloud.yaml` | **manuelle** jusqu'à la bascule |
| `trade-analysis-recette` (hors racine, temporaire) | `trade-analysis-pipeline` 0.1.0 | `trade-recette` | valeurs de production + environnement `demo` | manuelle, appliquée à la main |

Services avec état (PostgreSQL, MLflow, Argo Workflows) : services Onyxia actuels,
seulement **référencés** par les noms de leurs secrets, jusqu'à leur migration (P-02). Voir
[`services/`](services/README.md).

Instance ArgoCD : chart `argo-cd` 3.5.0 du catalogue Onyxia (ArgoCD v3.6.2), namespacée,
suivi des ressources par annotation. Interface :
<https://user-qbollietdgddi-argo-cd.user.lab.sspcloud.fr>.

## Arborescence

```
bootstrap/                  amorçage, seule étape appliquée à la main
├── argocd/                 chart (chart.yaml) et valeurs commentées de l'instance ArgoCD
├── appproject.yaml         projet `platform` : sources et destination autorisées
├── root-application.yaml   application racine `apps`
├── external-secrets/       SecretStore vers le Vault (brouillon inactif)
└── secrets.md              secrets attendus, origine, commandes de création sans valeur
apps/                       Applications de l'application racine, une par fichier
projects/
└── trade-analysis/         valeurs d'environnement des Applications du projet
    ├── recette/            Application temporaire de recette, hors racine
    └── external-secrets/   ExternalSecret du projet (brouillons inactifs)
services/                   services partagés : état actuel, cible (P-02)
docs/                       runbooks
ci/                         scripts de la CI, exécutables en local
.github/workflows/ci.yml    CI hors ligne, sans accès au cluster
```

## Runbooks

- [Amorçage](docs/amorcage.md) : instance ArgoCD, projet, application racine, secrets (M-06b).
- [Ajout d'un projet](docs/ajout-projet.md) : report du fragment `deploy/platform/` d'un projet.
- [Montée de version](docs/montee-de-version.md) : PR qui change la version du chart et l'étiquette d'image.
- [Retour arrière](docs/retour-arriere.md) : `git revert` ; retour d'urgence vers Helm.
- [Secrets](bootstrap/secrets.md) : inventaire, vérification, création, External Secrets.
- [Recette](projects/trade-analysis/recette/README.md) : Application temporaire de la bascule.

## Règles

1. **Aucun secret dans git.** Seulement des noms de secrets et de clés. Les valeurs vivent
   dans le cluster, puis dans le Vault une fois External Secrets activé. Les fichiers
   d'environnement sont ignorés par git et recherchés par la CI.
2. **Aucune modification du cluster hors ArgoCD**, sauf l'amorçage (`bootstrap/`) et la
   création des secrets documentés. Pas de `helm upgrade` ni de `kubectl apply/edit/patch`
   sur une ressource gérée par une Application.
3. **Tout changement passe par une PR** relue, avec une CI verte.
4. **Aucun finaliseur de suppression en cascade** sur les Applications de production et de
   services. Seule la recette en porte un.
5. **Synchronisation manuelle** des Applications de projet jusqu'à la validation de la
   bascule. Ensuite `automated` + `selfHeal`, et `prune` après la bascule seulement.
6. **Préfixe du projet** sur tout nom porté par un projet sur une ressource partagée.

## CI locale

La CI (`.github/workflows/ci.yml`) appelle les scripts de `ci/`. Ils tournent à l'identique
en local, sous Linux ou WSL, sans accès au cluster.

Outils requis : `helm` ≥ 3.8 (3.22 en CI), `kubeconform`, `yq` v4 (mikefarah) et `yamllint`.

```bash
yamllint --strict .              # style YAML
bash ci/check-secrets.sh         # recherche de valeurs de secrets
bash ci/render.sh                # rendu hors ligne de chaque Application → build/rendered/
bash ci/kubeconform.sh           # schémas Kubernetes, ArgoCD, Argo Workflows, CloudNativePG, External Secrets
```
