# Règles de travail du dépôt `platform`

Ce dépôt décrit l'état désiré d'une ou de plusieurs instances de plateforme (un namespace
chacune, `instances/<nom>/instance.yaml`), réconcilié par ArgoCD. Il ne contient que du YAML,
des gabarits Helm, de la documentation et les scripts de `ci/` et de `bootstrap/`.
Lire `README.md` (rôle, arborescence, règles) et `docs/` (runbooks) avant toute
modification.

## Cluster : confirmation obligatoire

- **Toute commande qui modifie le cluster** est annoncée en entier et **confirmée par
  l'utilisateur avant exécution**, une à une. Exemples :
  - `kubectl apply/create/delete/patch/edit/annotate/label/scale/rollout restart` ;
  - `helm install/upgrade/uninstall/rollback` ;
  - `argocd app sync/delete/set/rollback/patch`, et toute action équivalente dans
    l'interface ;
  - suspension ou reprise d'un `CronWorkflow`, soumission d'un `Workflow`.
- Les commandes en lecture seule (`get`, `describe`, `logs`, `helm list/get/template`,
  `argocd app get/diff/list`, `kubectl apply --dry-run=server`) restent permises. Elles ne
  doivent jamais afficher la valeur d'un secret.
- **Aucune modification du cluster hors ArgoCD**, sauf l'amorçage (`bootstrap/`, procédure
  de `docs/amorcage.md`) et la création des secrets documentés (`bootstrap/secrets.md`).
  Tout autre changement passe par un commit de ce dépôt.
- Les sous-agents ne lancent **aucune** commande qui modifie le cluster.

## Secrets

- **Aucune valeur de secret** dans un fichier du dépôt, dans un message de commit ou dans
  une sortie affichée. Seuls les noms de secrets et de clés, les références et les
  marqueurs `<…>` sont admis.
- Lire un secret : clés seulement
  (`-o go-template='{{range $k, $v := .data}}{{$k}} {{end}}'`), jamais `-o yaml` ni
  `jsonpath` sur `.data`.
- Un nouveau secret attendu s'inscrit dans le `project.yaml` du projet : nom, clés, usage. Il
  se crée par la procédure de `bootstrap/secrets.md`, depuis un fichier local non versionné.

## Instance et projets

- **Une valeur d'instance ne s'écrit que dans `instances/<nom>/instance.yaml`** : namespace,
  domaine, bucket, registres, dépôt git, adresses et secrets des services. Partout ailleurs,
  y compris dans la documentation, elle se lit dans ce fichier ou se désigne par une variable.
- **`projects/<projet>/` est la copie sans modification** du dossier `deploy/platform/` du
  projet. Un besoin propre à une instance se règle dans le fichier d'instance ; une correction
  du dossier se fait dans le dépôt du projet.

## Applications

- Aucun finaliseur `resources-finalizer.argocd.argoproj.io`. Supprimer une Application ne
  doit jamais supprimer ses ressources.
- `releaseName` explicite et version de chart exacte (`X.Y.Z`) sur chaque source de chart.
  Étiquette d'image immuable (`sha-…` ou `X.Y.Z`).
- Ne pas changer la `release` d'un composant déployé : les noms de ses ressources en
  dépendent.
- Synchronisation manuelle par défaut. `automatic` se choisit projet par projet, une fois la
  première synchronisation validée.
- Valeurs explicites, découverte par `lookup` désactivée : le rendu ne dépend que du dépôt.

## Conventions

- Commentaires YAML, README et runbooks en **français**, commentaires à formulation
  nominale (« Suivi des ressources par annotation », pas « Suivre … »), qui expliquent le
  pourquoi.
- Dans les fichiers YAML et les scripts, aucun identifiant de document d'architecture
  (décisions, risques…) : écrire la règle et sa raison à l'endroit où elle sert.

## Vérifications avant de proposer un diff

```bash
yamllint --strict . && bash ci/check-secrets.sh && bash ci/check-contract.sh \
  && bash ci/render.sh && bash ci/kubeconform.sh \
  && bash ci/check-fixtures.sh && bash ci/check-instance-values.sh
```

Pour un changement de valeurs ou de version, comparer aussi les rendus de `build/rendered/`
avant et après (`docs/montee-de-version.md`).

## Git

- **Jamais de commit**, d'amend, de rebase, de tag ni de push : l'utilisateur relit le diff,
  commite et pousse lui-même. ArgoCD ne lit que ce qui est poussé.
- Proposer les messages au format Conventional Commits, en anglais
  (`<type>(<portée>): <résumé>` puis un corps qui explique le pourquoi), avec la commande
  `git add …` exacte de chaque commit.
