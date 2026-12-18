# Argo Workflows

Exécution et planification des pipelines. Un contrôleur limité au namespace (`--namespaced`),
partagé par les projets, déployé par l'Application `service-argo-workflows`. Les CRD doivent
déjà exister sur le cluster : les installer demande des droits hors du namespace.

## Ce que le chart crée

| Ressource | Rôle |
|---|---|
| chart `argo-workflows` d'argo-helm, en dépendance (`Chart.yaml`) | contrôleur seul : ni interface web, ni CRD, ni ressource cluster-scoped (`singleNamespace`) |
| `ServiceAccount`, `Role`, `RoleBinding` au nom de `services.argo-workflows.serviceAccount` | compte des pods des workflows, droits de l'exécuteur seulement (suivre son pod, lire ses journaux, rendre ses résultats) |

Le chart refuse de se rendre si `services.argo-workflows.version` n'est pas la version mineure
du contrôleur épinglé (`controllerVersion` de `values.yaml`). Les charts des projets en
déduisent la forme des CronWorkflow (`schedules` à partir de la 3.6, `schedule` avant).

Monter de version : changer la dépendance de `Chart.yaml`, lancer
`helm dependency update services/argo-workflows` (met à jour `Chart.lock`), changer
`controllerVersion` et, dans le fichier d'instance, `version`. Relancer ensuite l'étape 3 de
l'[amorçage](../../docs/amorcage.md) si le dépôt de la dépendance change.

## Valeurs du fichier d'instance

À renseigner quel que soit le mode, car les charts des projets en dépendent :

- `version` : version mineure du contrôleur ;
- `serviceAccount` : compte sous lequel tournent les pods des workflows. Les projets l'utilisent
  sans le gérer.

En mode `external`, la version se lit sur l'image du contrôleur :

```bash
NS=$(yq '.namespace' instances/ssp-cloud/instance.yaml)
kubectl get deployment -n "$NS" \
  -o jsonpath='{range .items[*]}{.metadata.name}{" "}{..image}{"\n"}{end}' | grep workflow-controller
```

## Un seul contrôleur par namespace

Deux contrôleurs namespacés traiteraient les mêmes workflows. Avant la première synchronisation,
retirer tout autre contrôleur du namespace (par exemple un service lancé depuis Onyxia). Son
compte des workflows, s'il porte le même nom, disparaît avec lui puis est recréé par ce chart :
éviter qu'une planification tombe dans l'intervalle.
