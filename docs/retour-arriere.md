# Retour arrière

Tout déploiement est un commit de ce dépôt. Le retour arrière l'est aussi :

```bash
git revert <commit de la montée de version>
# PR, CI verte, fusion
```

Ensuite :

- environnement `manual` : `argocd app diff <application>`, puis `argocd app sync <application>`,
  qui modifie le cluster 🔶 ;
- environnement `automatic` : ArgoCD revient seul à l'état du commit annulé.

Le retour arrière ne restaure aucune donnée et ne recalcule rien de lui-même. Pour un pipeline,
les registres de fraîcheur décident des recalculs aux exécutions suivantes, comme pour un
déploiement.

À ne **pas** faire : `argocd app rollback`, `helm rollback`, ou une modification à la main d'une
ressource synchronisée. L'état du cluster divergerait du dépôt, et ArgoCD corrigerait l'écart ou
le signalerait (`OutOfSync`).

Si ArgoCD lui-même est indisponible, les ressources déployées continuent de fonctionner sans
lui : le réinstaller par l'[amorçage](amorcage.md).
