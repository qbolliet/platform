# Argo Workflows

Exécution et planification des pipelines. Chart à écrire ici.

**Cible** : un contrôleur limité au namespace (`--namespaced`), partagé par les projets. Les CRD
doivent déjà exister sur le cluster : les installer demande des droits hors du namespace.

À renseigner dans l'instance quel que soit le mode, car les charts des projets en dépendent :

- `version` : version mineure du contrôleur. Elle décide de la forme des CronWorkflow
  (`schedules` à partir de la 3.6, `schedule` avant) ;
- `serviceAccount` : compte sous lequel tournent les pods des workflows. Les projets l'utilisent
  sans le gérer.

La version se lit sur l'image du contrôleur :

```bash
NS=$(yq '.namespace' instances/ssp-cloud/instance.yaml)
kubectl get deployment -n "$NS" \
  -o jsonpath='{range .items[*]}{.metadata.name}{" "}{..image}{"\n"}{end}' | grep workflow-controller
```
