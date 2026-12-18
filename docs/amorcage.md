# Amorçage

L'amorçage est la **seule** étape appliquée à la main. Il installe ArgoCD dans le namespace de
l'instance, puis son projet et l'application racine. Ensuite, tout changement passe par un
commit de ce dépôt.

🔶 signale une commande qui modifie le cluster. Chacune s'exécute seule, après relecture.

## Prérequis

- Un terminal qui a le rôle `admin` sur le namespace (par exemple un service VSCode d'Onyxia),
  avec `kubectl`, `helm` (≥ 3.8), `yq` v4 et la CLI `argocd`.
- Le fichier d'instance poussé sur la branche que lit ArgoCD (`git.revision`), CI verte. ArgoCD
  lit le dépôt distant, pas la copie locale.
- Les charts des projets activés publiés et publics.

Les commandes lisent leurs valeurs dans le fichier d'instance. À lancer dans chaque nouveau
terminal, depuis la racine du dépôt :

```bash
INSTANCE=ssp-cloud
FICHIER=instances/$INSTANCE/instance.yaml
NS=$(yq '.namespace' $FICHIER)

# Chart d'ArgoCD et ses valeurs : communes, puis propres à l'instance
CHART=bootstrap/argocd/chart.yaml
bash bootstrap/argocd/instance-values.sh $INSTANCE > /tmp/argocd-instance.yaml
ARGOCD_HOST=$(yq '.ingress.hostname' /tmp/argocd-instance.yaml)
argocd_chart() {   # argocd_chart template, ou argocd_chart upgrade --install
  helm "$@" "$(yq '.releaseName' $CHART)" "$(yq '.chart' $CHART)" \
    --repo "$(yq '.repository' $CHART)" --version "$(yq '.version' $CHART)" \
    -n "$NS" -f bootstrap/argocd/values.yaml -f /tmp/argocd-instance.yaml
}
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

# Rendu identique à celui de la CI, validé par le serveur sans rien créer
argocd_chart template > /tmp/argocd.yaml
kubectl apply --dry-run=server -n "$NS" -f /tmp/argocd.yaml
```

## 1. Instance ArgoCD 🔶

```bash
argocd_chart upgrade --install

kubectl rollout status statefulset/argocd-application-controller -n "$NS" --timeout=5m
kubectl rollout status deployment/argocd-repo-server -n "$NS" --timeout=5m
kubectl rollout status deployment/argocd-server -n "$NS" --timeout=5m
```

L'instance ne crée aucune ressource cluster-scoped : ni CRD, ni ClusterRole.

## 2. Compte administrateur 🔶

```bash
# Mot de passe initial (affiché dans le terminal personnel uniquement)
argocd admin initial-password -n "$NS"
argocd login "$ARGOCD_HOST" --username admin --grpc-web
argocd account update-password
# Secret initial devenu inutile
kubectl delete secret argocd-initial-admin-secret -n "$NS"
```

Adresse de l'interface : `echo "https://$ARGOCD_HOST"`. Sans Ingress,
`kubectl port-forward svc/argocd-server -n "$NS" 8080:443`, puis
`argocd login localhost:8080 --insecure`.

## 3. Projet et application racine 🔶

```bash
helm template platform . --set instance=$INSTANCE,bootstrap=true > /tmp/racine.yaml
less /tmp/racine.yaml                          # un AppProject et une Application
kubectl apply -n "$NS" -f /tmp/racine.yaml
```

La racine se synchronise seule. Elle ne crée que des objets Application : ceux des environnements
`manual` ne déploient rien tant que leur synchronisation n'est pas demandée.

L'`AppProject` admet aussi les dépôts des dépendances des charts de services `managed`
(`dependencies` de `services/<nom>/Chart.yaml`). Il ne fait pas partie de ce que la racine
synchronise : **relancer cette étape** après le commit qui active un tel service ou qui change
une dépendance, sans quoi ArgoCD refuse de rendre le chart.

## 4. Vérifications (lecture seule)

```bash
argocd app get "$(yq '.argocd.rootApplication' $FICHIER)" --refresh   # Synced, Healthy
argocd app list                                                       # une ligne par composant
argocd app diff <application> || true                                 # effet d'une synchronisation
```

## 5. Secrets, puis première synchronisation

Créer les secrets attendus ([`bootstrap/secrets.md`](../bootstrap/secrets.md)) 🔶, puis
synchroniser chaque Application : `argocd app sync <application>` 🔶.

Un composant déjà installé à la main par Helm, sous la même release, se désinstalle avant
(`helm list -n "$NS"`, puis `helm uninstall` 🔶) : Helm et ArgoCD ne doivent jamais gérer les
mêmes ressources.

## Réinstaller ou monter de version l'instance

Modifier `bootstrap/argocd/chart.yaml`, et `bootstrap/argocd/values.yaml` s'il le faut. Faire une
PR et attendre la CI verte. Relancer ensuite les étapes 0 et 1. Les Applications, stockées comme
ressources dans le namespace, survivent à une mise à jour.
