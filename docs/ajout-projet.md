# Ajout d'un projet

Un projet généré par le template `armature` décrit, dans son dossier `deploy/platform/`, ce
que son backend (et son frontend éventuel) attend du cluster. C'est un **fragment à
reporter** ici : aucun outil ne l'applique. Le dépôt `platform` ne référence que des
artefacts **publiés** (charts OCI, étiquettes d'image), jamais un chemin d'un autre dépôt.

## Correspondance

| Fragment du projet (`deploy/platform/`) | Destination dans ce dépôt | Adaptation |
|---|---|---|
| `application*.yaml` | `apps/<projet>-<composant>.yaml`, une Application par fichier | `metadata.namespace` et `destination.namespace` = namespace de l'instance ; `project: platform` ; valeurs `$values/projects/<projet>/…` ; aucun finaliseur ; synchronisation manuelle pour commencer |
| `values-<composant>-<env>.yaml` | `projects/<projet>/values-<composant>-<env>.yaml` | étiquette d'image immuable, noms des secrets explicites, découverte désactivée |
| `external-secrets.yaml` | `projects/<projet>/external-secrets/` | `secretStoreRef` du namespace ; inactif tant que le Vault n'est pas activé (`bootstrap/secrets.md`) |
| `databases.yaml`, `roles.yaml` | `services/postgresql/` (après P-02) | bases et rôles **préfixés** par le projet ; d'ici là, base créée dans le service PostgreSQL actuel |

## Règles

- **Préfixe** : tout nom porté par le projet sur une ressource partagée est préfixé par le
  projet. Sont concernés : WorkflowTemplate, CronWorkflow, mutex, secrets, compte de
  service, bases et rôles PostgreSQL, préfixe S3, expériences MLflow.
- **`releaseName` explicite** sur chaque source de chart. Sinon, ArgoCD prend le nom de
  l'Application, et les noms des ressources changeraient avec lui.
- **Version exacte** du chart (`X.Y.Z`) et étiquette d'image immuable.
- **Aucun secret** : seulement des noms de secrets. Inscrire chaque secret attendu dans
  `bootstrap/secrets.md`.
- **Aucun finaliseur de suppression en cascade**, sauf sur une Application temporaire de
  recette rangée hors de `apps/`.

## Étapes

1. Reporter les fichiers, puis lancer la CI locale (voir le README) : rendu, schémas,
   secrets et style doivent être verts. `ci/render.sh` rend automatiquement toute
   Application de `apps/`.
2. Créer les secrets attendus (`bootstrap/secrets.md`) 🔶.
3. PR, fusion. L'application racine crée l'Application, sans la synchroniser.
4. `argocd app diff <application>`, puis `argocd app sync <application>` 🔶.
5. Une fois le projet validé, PR qui passe l'Application en `automated` + `selfHeal` (et
   `prune` si le projet ne partage aucune ressource).
