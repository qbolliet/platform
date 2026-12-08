# Recette de trade-analysis (temporaire)

`application.yaml` déclare l'Application `trade-analysis-recette`. Elle sert à prouver sur le
cluster, avant la bascule de la production (R-12), que le nouveau chart et la nouvelle image
ne déclenchent aucun recalcul.

Ce dossier n'est **pas** sous `apps/`. L'application racine ne le voit pas : la recette est
appliquée à la main, puis supprimée.

| Propriété | Valeur | Pourquoi |
|---|---|---|
| Chart | `trade-analysis-pipeline` 0.1.0, valeurs de production + surcharges | recetter exactement ce qui sera déployé |
| `releaseName` | `trade-recette` | label d'instance distinct de la production (`trade`) |
| `kedroEnv` | `demo` | périmètre de présentation, catalogues `demo_*` |
| `workflow.name` | `trade-pipeline-recette` | WorkflowTemplate, CronWorkflow et pré-vol distincts de la production |
| `workflow.runMutex` | `trade-pipeline-recette-run` | une recette ne bloque jamais une exécution de production |
| `schedules.suspend` | `true` | exécutions soumises à la main |
| Frontend | aucun | le tableau de bord n'est pas recetté ici |
| Secrets, compte de service | aucun créé | `secrets.create: false`, `serviceAccount.create: false` |
| Finaliseur | `resources-finalizer.argocd.argoproj.io` | sa suppression nettoie ce qu'elle a créé (seule Application du dépôt à le porter) |

## Utilisation (R-12, commandes confirmées une à une)

```bash
NS=user-qbollietdgddi
TAG=sha-xxxxxxx   # étiquette publiée par la CI du projet

# Création (sans commit : l'étiquette est substituée à la volée)
sed "s/<TAG>/${TAG}/" projects/trade-analysis/recette/application.yaml | kubectl apply -n "$NS" -f -

# Contrôle du rendu, puis synchronisation (pré-vol PreSync compris)
argocd app diff trade-analysis-recette
argocd app sync trade-analysis-recette

# Soumission d'une exécution (pas de CLI argo dans les pods : un Workflow par kubectl)
kubectl create -n "$NS" -f - <<'EOF'
apiVersion: argoproj.io/v1alpha1
kind: Workflow
metadata:
  generateName: trade-pipeline-recette-daily-
spec:
  workflowTemplateRef: {name: trade-pipeline-recette}
  entrypoint: daily
  activeDeadlineSeconds: 82800
EOF
```

## Suppression

Avant de supprimer, vérifier que la recette ne possède **aucune ressource partagée** :

```bash
argocd app resources trade-analysis-recette
# attendu : WorkflowTemplate/CronWorkflow trade-pipeline-recette*, ConfigMap et Pod
# trade-pipeline-recette-preflight ; ni Secret, ni ServiceAccount, ni ressource de production
```

Puis supprimer avec cascade (finaliseur), après confirmation :

```bash
kubectl delete application trade-analysis-recette -n "$NS"
```
