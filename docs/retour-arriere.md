# Retour arrière

## Cas courant : `git revert`

Tout déploiement est un commit de ce dépôt. Le retour arrière l'est aussi :

```bash
git revert <commit de la montée de version>
# PR, CI verte, fusion
```

Ensuite :
- **synchronisation manuelle** (avant la validation de la bascule) :
  `argocd app diff <application>`, puis `argocd app sync <application>` 🔶 ;
- **synchronisation automatique** (après la bascule) : ArgoCD revient seul à l'état du
  commit annulé.

Le retour arrière ne recalcule rien de lui-même. Les empreintes de fraîcheur décident des
recalculs aux exécutions suivantes, comme pour un déploiement.

À ne **pas** faire : `argocd app rollback` ou une modification à la main d'une ressource
synchronisée. L'état du cluster divergerait du dépôt, et ArgoCD corrigerait l'écart
(`selfHeal`) ou le signalerait (`OutOfSync`).

## Retour d'urgence vers Helm

Ce retour sert si ArgoCD lui-même est en cause : l'instance est indisponible, ou une
synchronisation a abîmé les ressources et un `git revert` ne suffit pas. Le principe :

1. supprimer l'Application **sans cascade**. Aucune Application de production ne porte de
   finaliseur : la suppression laisse en place le WorkflowTemplate, les CronWorkflow et les
   workflows en cours ;
2. restaurer les enregistrements de la release Helm (`sh.helm.release.v1.trade.v*`),
   sauvegardés hors du dépôt avant la bascule ;
3. `helm rollback trade <révision>` vers l'ancien chart et l'ancienne image.

Les commandes **exactes** de cette procédure sont écrites et testées sur la recette pendant
la bascule (R-12). Elles seront reportées ici à ce moment. Tant qu'elles ne le sont pas, ce
retour n'est pas disponible.

Après un retour d'urgence, ne plus synchroniser l'Application concernée : Helm et ArgoCD
ne doivent jamais gérer les mêmes ressources en même temps.
