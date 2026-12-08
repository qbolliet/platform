# Argo Workflows

## État actuel : service Onyxia

| Élément | Valeur |
|---|---|
| Release | `argo-workflows-470615`, chart `argo-workflows-1.0.7` (`inseefrlab/helm-charts-automation`, enveloppe d'argo-helm 0.45.x) |
| Contrôleur | `quay.io/argoproj/workflow-controller:v3.6.10`, lancé avec `--namespaced` ; CRD préinstallées sur le cluster |
| Compte de service | `workflow` (avec Role et RoleBinding `workflow`), créé par la release. Les projets l'utilisent sans le gérer (`serviceAccount.create: false`) |
| Version déclarée par les projets | `argo.version: "3.6"` (forme `schedules` des CronWorkflow) |

Argo Workflows n'a pas de Secret de découverte. Sa version se lit sur l'image du Deployment
du contrôleur :

```bash
kubectl get deployment -n user-qbollietdgddi \
  -o jsonpath='{range .items[*]}{.metadata.name}{" "}{..image}{"\n"}{end}' | grep workflow-controller
```

## Cible (P-02, si possible)

Un contrôleur namespacé, partagé par les projets du namespace, chart épinglé à la version
relevée sur le cluster, déclaré ici et synchronisé par ArgoCD (`automated` + `selfHeal`). Le
compte de service `workflow` et ses droits doivent survivre à la migration : les ressources
de chaque projet y font référence.
