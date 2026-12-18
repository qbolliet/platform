# Montée de version d'un projet

Déployer une nouvelle version, c'est **une PR qui change le fichier d'instance**. Aucun `helm
upgrade`, aucun `kubectl apply` sur une ressource d'un projet.

🔶 signale une commande qui modifie le cluster.

## Ce qui change

| Changement | Où |
|---|---|
| Nouvelle image | `projects.<projet>.environments.<env>.imageTag` du fichier d'instance |
| Nouvelle version de chart, pour un environnement | `versions: {<composant>: X.Y.Z}`, au même endroit |
| Nouvelle version de chart, pour tous | le projet met à jour son `project.yaml`, puis son dossier est recopié ([ajout d'un projet](ajout-projet.md)) ; retirer alors les `versions` devenues inutiles |
| Nouvelle valeur, base ou secret | dossier du projet, recopié de même |

L'étiquette d'image est dans l'instance et non dans le projet : un commit ne peut pas contenir sa
propre empreinte, et deux environnements peuvent ainsi porter deux versions.

- L'étiquette est toujours immuable (`sha-…` ou `X.Y.Z`). Le rendu refuse `main` et `latest`.
- Une version publiée n'est jamais réécrite : republier, c'est publier une nouvelle version.
  Sinon, ce qui est déployé changerait sans qu'aucun commit ne le montre.
- Les charts d'un même projet portent la même version, même quand un seul a changé.

## Étapes

1. Vérifier que l'image et les charts sont publiés.
2. PR qui change l'environnement `demo`, puis recette (ci-dessous).
3. PR qui donne la même version à la production.

Effet d'une PR sur le cluster, par comparaison des rendus :

```bash
INSTANCE=ssp-cloud
git worktree add /tmp/platform-main main
(cd /tmp/platform-main && RENDER_DIR=/tmp/render-main bash ci/render.sh $INSTANCE)
bash ci/render.sh $INSTANCE
diff -ru /tmp/render-main/$INSTANCE build/rendered/$INSTANCE
git worktree remove --force /tmp/platform-main
```

Après la fusion :

- environnement `manual` : `argocd app diff <application>`, puis `argocd app sync <application>`
  🔶. Le pré-vol d'un pipeline s'exécute d'abord et bloque la synchronisation s'il échoue ;
- environnement `automatic` : ArgoCD synchronise seul. Suivre `argocd app get <application>`.

Une exécution en cours garde sa copie du WorkflowTemplate. La nouvelle image ne sert qu'aux
exécutions suivantes.

## Recette en `demo`

`demo` est un environnement permanent de `trade-analysis`. Il tourne dans le même namespace que
la production, avec ses propres releases, bases, nom d'hôte et mutex. Ses planifications sont
suspendues : une exécution se lance à la main.

> **À savoir avant la première recette.** Jusqu'à `sha-d865ada` incluse, l'image publie encore
> `demo` dans le catalogue `serving` de la production, sous le schéma `demo_dashboard`, et non
> dans `demo_serving`. Tant que le projet ne l'a pas corrigé, ne pas lancer `demo` à côté d'une
> production réelle ; son tableau de bord resterait d'ailleurs vide.

```bash
NS=$(yq '.namespace' instances/ssp-cloud/instance.yaml)
argocd app sync trade-analysis-pipeline-demo      # 🔶

# Une exécution du point d'entrée `daily` 🔶
kubectl create -n "$NS" -f - <<'YAML'
apiVersion: argoproj.io/v1alpha1
kind: Workflow
metadata:
  generateName: trade-pipeline-demo-daily-
spec:
  workflowTemplateRef: {name: trade-pipeline-demo}
  entrypoint: daily
  activeDeadlineSeconds: 82800
YAML

kubectl get workflows -n "$NS" -w
argocd app sync trade-analysis-dashboard-demo     # 🔶, une fois les tables publiées
```

Les étapes de publication et de maintenance gardent un mutex commun aux deux environnements, fixé
par le chart : à ces étapes, une recette peut attendre la production, et inversement.

## Vérification

- `argocd app get <application>` : `Synced`, `Healthy`.
- Pipeline : prochaine exécution réussie, avec la nouvelle étiquette sur les pods.
