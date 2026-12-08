# Amorçage (M-06b)

L'amorçage est la **seule** étape appliquée à la main. Il installe l'instance ArgoCD du
namespace, son projet et l'application racine. Ensuite, tout changement passe par un commit
dans ce dépôt.

À la fin de l'amorçage, **rien n'a changé** pour la production : les Applications
`trade-analysis-pipeline` et `trade-analysis-dashboard` existent, mais elles sont
`OutOfSync` et ne sont jamais synchronisées avant la bascule (R-12).

Chaque commande qui modifie le cluster est signalée par 🔶. Elle s'exécute une à une,
après relecture.

## Prérequis

- Un service VSCode Onyxia avec un rôle `admin` sur le namespace, et `kubectl`, `helm`
  (≥ 3.8) et la CLI `argocd`.
- Ce dépôt poussé sur GitHub (`main`) et sa CI verte. ArgoCD lit le dépôt public
  `https://github.com/qbolliet/platform.git`, pas la copie locale.
- Les charts `ghcr.io/qbolliet/charts/trade-analysis-{pipeline,dashboard}` 0.1.0 publics.

```bash
NS=user-qbollietdgddi
git clone https://github.com/qbolliet/platform.git && cd platform   # ou git pull
```

## 0. Contrôles en lecture seule

```bash
# Namespace courant et droits
kubectl config view --minify -o jsonpath='{..namespace}{"\n"}'
kubectl auth can-i create applications.argoproj.io -n "$NS"
kubectl auth can-i create appprojects.argoproj.io -n "$NS"
kubectl get crd applications.argoproj.io appprojects.argoproj.io

# Aucune instance ArgoCD déjà présente dans le namespace
helm list -n "$NS"
kubectl get deploy,statefulset -n "$NS" | grep -i argocd || echo "aucune instance"

# Rendu de l'instance, identique à celui de la CI ; validation par le serveur sans rien créer
helm template argocd argo-cd --repo https://inseefrlab.github.io/helm-charts-automation \
  --version 3.5.0 -n "$NS" -f bootstrap/argocd/values.yaml > /tmp/argocd.yaml
kubectl apply --dry-run=server -n "$NS" -f /tmp/argocd.yaml
```

Les coordonnées du chart (dépôt, version, nom de release) sont dans
`bootstrap/argocd/chart.yaml`. La commande ci-dessus doit les reprendre à l'identique.

## 1. Instance ArgoCD 🔶

```bash
helm upgrade --install argocd argo-cd \
  --repo https://inseefrlab.github.io/helm-charts-automation --version 3.5.0 \
  -n "$NS" -f bootstrap/argocd/values.yaml

kubectl rollout status statefulset/argocd-application-controller -n "$NS" --timeout=5m
kubectl rollout status deployment/argocd-repo-server -n "$NS" --timeout=5m
kubectl rollout status deployment/argocd-server -n "$NS" --timeout=5m
```

L'instance est une release Helm (`argocd`), comme les services lancés depuis Onyxia. Ses
valeurs sont celles de ce dépôt. Elle ne crée aucune ressource cluster-scoped : ni CRD, ni
ClusterRole.

## 2. Compte administrateur 🔶

```bash
# Mot de passe initial (affiché dans le terminal personnel uniquement)
argocd admin initial-password -n "$NS"
argocd login user-qbollietdgddi-argo-cd.user.lab.sspcloud.fr --username admin --grpc-web
argocd account update-password
# Secret initial devenu inutile
kubectl delete secret argocd-initial-admin-secret -n "$NS"
```

Interface : <https://user-qbollietdgddi-argo-cd.user.lab.sspcloud.fr>. Sans Ingress
(`ingress.enabled: false`) : `kubectl port-forward svc/argocd-server -n "$NS" 8080:443`,
puis `argocd login localhost:8080 --insecure`.

## 3. Projet et application racine 🔶

```bash
kubectl apply -n "$NS" -f bootstrap/appproject.yaml
kubectl apply -n "$NS" -f bootstrap/root-application.yaml
```

L'application racine `apps` se synchronise seule et crée les Applications de `apps/`, sans
les synchroniser.

## 4. Vérifications (lecture seule)

```bash
argocd app get apps --refresh                  # Synced, Healthy
argocd app list                                # trade-analysis-pipeline, trade-analysis-dashboard
argocd app get trade-analysis-pipeline         # OutOfSync, aucune opération de synchronisation
argocd app get trade-analysis-dashboard        # OutOfSync (ressources absentes), aucune synchronisation
argocd app diff trade-analysis-pipeline || true   # aperçu de la bascule ; ne modifie rien
```

**Ne synchroniser aucune Application de projet.** Le tag d'image `<TAG>` n'est pas encore
renseigné. Sa valeur est d'ailleurs invalide pour Kubernetes : une synchronisation par
erreur échouerait avant de modifier quoi que ce soit.

## 5. Secrets

Normalement, il n'y a rien à créer : les secrets `trade-*` et `comtrade-api-credentials`
existent déjà. Vérifier leurs clés, sans valeur, avec la commande de
[`bootstrap/secrets.md`](../bootstrap/secrets.md#vérification-noms-de-clés-seulement-jamais-de-valeur).
Créer un secret absent (en particulier `trade-superset-credentials`) avec la procédure du
même fichier 🔶.

## 6. À noter pour la bascule

- L'URL d'ArgoCD et le moyen de s'y authentifier (CLI `argocd` ou interface).
- Le résultat de `argocd app diff trade-analysis-pipeline`.

## Réinstaller ou monter de version l'instance

Modifier `bootstrap/argocd/chart.yaml`, et `bootstrap/argocd/values.yaml` s'il le faut. Faire
une PR et attendre la CI verte. Relancer ensuite les commandes des étapes 0 et 1 avec la
nouvelle version. Les Applications, stockées comme ressources dans le namespace, survivent à
une mise à jour de l'instance.
