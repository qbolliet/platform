# Argo Workflows

Exécution et planification des pipelines. Un contrôleur limité au namespace (`--namespaced`),
partagé par les projets, déployé par l'Application `service-argo-workflows`. Les CRD doivent
déjà exister sur le cluster : les installer demande des droits hors du namespace.

## Ce que le chart crée

| Ressource | Rôle |
|---|---|
| chart `argo-workflows` d'argo-helm, en dépendance (`Chart.yaml`) | contrôleur : ni CRD, ni ressource cluster-scoped (`singleNamespace`) |
| `ServiceAccount`, `Role`, `RoleBinding` au nom de `services.argo-workflows.serviceAccount` | compte des pods des workflows, droits de l'exécuteur seulement (suivre son pod, lire ses journaux, rendre ses résultats) |
| `<release>-server` : `Deployment`, `Service`, `Ingress`, compte et rôle | interface web, **seulement si** `services.argo-workflows.host` est renseigné (voir plus bas) |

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

Facultatif, en mode `managed` :

- `host` : nom court de l'interface web. Absent, le contrôleur reste seul.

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

## Interface web (facultative)

Sans interface, l'état des workflows se lit par `kubectl get workflows` et dans l'interface
d'ArgoCD. Pour la proposer aux utilisateurs, nommer un hôte dans le fichier d'instance, puis
pousser et synchroniser `service-argo-workflows` :

```yaml
services:
  argo-workflows:
    host: argo-workflows   # adresse complète déduite de hostPattern
```

Retirer `host` revient au contrôleur seul. ArgoCD ne supprime pas les ressources de l'interface
(pas de `prune`) : elles se suppriment ensuite à la main, en regardant d'abord
`argocd app get service-argo-workflows` 🔶.

```bash
NS=$(yq '.namespace' instances/<instance>/instance.yaml)
kubectl delete deployment,service,ingress,rolebinding,role,serviceaccount \
  -n "$NS" -l app.kubernetes.io/name=argo-workflows-server,app.kubernetes.io/instance=argo-workflows
```

L'image du serveur (`ui.image` de `values.yaml`) suit la version du contrôleur : le chart refuse
de se rendre si sa version mineure diffère de `controllerVersion`.

### Connexion

L'authentification est en mode `client`. L'interface demande un jeton Kubernetes et n'agit
qu'avec les droits de ce jeton. Le compte du serveur ne lit que la configuration du
contrôleur. Le mode `server`, celui du service Onyxia, ouvrirait les workflows du namespace à
quiconque atteint l'adresse publique.

Jeton d'un utilisateur qui a accès au namespace, depuis un terminal de ce namespace (un
service VSCode d'Onyxia par exemple) :

```bash
NS=$(yq '.namespace' instances/<instance>/instance.yaml)
# Compte du pod courant ; un autre compte du namespace convient s'il a les droits voulus
COMPTE=$(kubectl get pod "$HOSTNAME" -n "$NS" -o jsonpath='{.spec.serviceAccountName}')
kubectl create token "$COMPTE" -n "$NS" --duration=8h
```

Coller dans le champ de connexion de l'interface `Bearer ` suivi du jeton. Le jeton donne les
droits de son compte : le garder pour soi, comme un mot de passe. Il expire après la durée
demandée.
