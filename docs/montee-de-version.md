# Montée de version d'un projet

Déployer une nouvelle version, c'est **une PR dans ce dépôt**. Aucun `helm upgrade`, aucun
`kubectl apply` sur une ressource d'un projet.

## Version des charts

- Les deux charts d'un projet (backend et frontend) portent toujours la même version, même
  quand un seul a changé.
- L'étiquette `charts-vX.Y.Z` du projet porte cette version ; sa CI le vérifie et ne publie
  rien en cas d'écart.
- Une étiquette n'est jamais réutilisée : republier, c'est publier une nouvelle version, puis
  ouvrir une PR dans ce dépôt. Une version réécrite changerait ce qui est déjà déployé sans
  qu'aucun commit de ce dépôt ne le montre.

## Backend (`trade-analysis-pipeline`)

1. Le projet publie :
   - l'image `ghcr.io/qbolliet/trade-analysis:sha-<court>` (CI de `trade-analysis`, à chaque
     commit de `main`) ;
   - si le chart a changé, une nouvelle version du chart (`charts-vX.Y.Z` →
     `ghcr.io/qbolliet/charts/trade-analysis-pipeline:X.Y.Z`).
2. PR dans ce dépôt, qui change :
   - `image.tag` dans `projects/trade-analysis/values-pipeline-cloud.yaml` (toujours une
     étiquette immuable `sha-…` ou `X.Y.Z`, jamais `main` ni `latest`) ;
   - `targetRevision` dans `apps/trade-analysis-pipeline.yaml`, si le chart change.
3. La CI de la PR rend le chart avec les nouvelles valeurs et valide les schémas. Relire le
   diff du rendu en local, entre `main` et la branche de la PR :

   ```bash
   git worktree add /tmp/platform-main main
   (cd /tmp/platform-main && RENDER_DIR=/tmp/render-main bash ci/render.sh)
   bash ci/render.sh
   diff -u /tmp/render-main/trade-analysis-pipeline.yaml build/rendered/trade-analysis-pipeline.yaml
   git worktree remove /tmp/platform-main
   ```

   Pour un simple changement d'image, seules l'étiquette (image du pré-vol, paramètre
   `image-tag`, label `app.kubernetes.io/version`) et, au besoin, `imagePullPolicy`
   changent.

4. Fusion. Ensuite :
   - **avant la validation de la bascule** (synchronisation manuelle) :
     `argocd app diff trade-analysis-pipeline`, puis `argocd app sync
     trade-analysis-pipeline` 🔶. Le pré-vol (hook PreSync) s'exécute d'abord : il contrôle
     les clés des secrets, MLflow, PostgreSQL et S3, et bloque la synchronisation s'il
     échoue ;
   - **après la bascule** (`automated` + `selfHeal`) : ArgoCD synchronise seul. Suivre
     `argocd app get trade-analysis-pipeline`.

Une exécution en cours garde sa copie du WorkflowTemplate. La nouvelle image ne sert qu'aux
exécutions suivantes.

## Frontend (`trade-analysis-dashboard`)

Même principe : `targetRevision` dans `apps/trade-analysis-dashboard.yaml` et, s'il le faut,
les valeurs de `projects/trade-analysis/values-dashboard-cloud.yaml`. Le Job d'import du
tableau de bord (hook PostSync) s'exécute après chaque synchronisation.

## Vérification

- `argocd app get <application>` : `Synced`, `Healthy`.
- Backend : prochaine exécution planifiée réussie, avec la nouvelle étiquette sur les pods
  (`kubectl get wf -n user-qbollietdgddi`).

## Automatisation (facultative)

Un workflow du projet peut ouvrir la PR lors d'une étiquette de version, avec un jeton de
portée limitée à ce dépôt. Il n'existe pas encore.
