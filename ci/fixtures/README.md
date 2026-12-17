# Données de test de la CI

Rien ici n'est déployé. `ci/render.sh` copie le chart racine et ces dossiers dans
`build/fixtures/`, hors de portée d'ArgoCD.

| Dossier | Contenu |
|---|---|
| `instances/autre-hebergeur/` | autre namespace, domaine, bucket et hébergeur git ; `trade-analysis` y est déployé sans retouche, et des services sont `managed` |
| `instances/projet-tiers/` | un projet sans `armature`, ni API, ni portail |
| `projects/exemple-api/` | projet qui expose un catalogue à l'API |
| `projects/exemple-web/` | projet réduit à un chart web quelconque |
| `charts/exemple-web/` | chart de ces deux projets, lu localement au lieu du registre fictif |
| `service/` | chart de remplacement des services `managed`, qui montre dans un ConfigMap ce que la plateforme leur transmet |

Les charts réels cités par une instance fictive sont lus dans le registre de la première
instance de `instances/` : le registre fictif n'existe pas.

Si tu retires `trade-analysis` du dépôt, remplace-le dans `instances/autre-hebergeur/` par l'un
de tes projets.
