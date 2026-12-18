# Données de test de la CI

Rien ici n'est déployé. `ci/render.sh` copie le chart racine et ces dossiers dans
`build/fixtures/`, hors de portée d'ArgoCD.

| Dossier | Contenu |
|---|---|
| `instances/autre-hebergeur/` | autre namespace, domaine, bucket et hébergeur git ; `trade-analysis` y est déployé sans retouche, et des services sont `managed` |
| `instances/projet-tiers/` | un projet sans `armature`, ni API, ni portail |
| `projects/exemple-api/` | projet qui expose un catalogue à l'API |
| `projects/exemple-web/` | projet réduit à un chart web quelconque |
| `projects/forecast-toy/` | projet généré par le template armature (DuckLake, résultats exposés à l'API), déclaration copiée sans retouche |
| `charts/exemple-web/` | chart de ces deux projets, lu localement au lieu du registre fictif |
| `charts/forecast-toy-pipeline/` | chart backend de `forecast-toy`, avec la bibliothèque `armature-pipeline` dépaquetée dans `charts/` |
| `service/` | chart de remplacement des services `managed`, qui montre dans un ConfigMap ce que la plateforme leur transmet |

Les charts réels cités par une instance fictive sont lus dans le registre de la première
instance de `instances/` : le registre fictif n'existe pas.

Si tu retires `trade-analysis` du dépôt, remplace-le dans `instances/autre-hebergeur/` par l'un
de tes projets.

`forecast-toy` vient de `examples/forecast-toy` du dépôt armature. Pour le rafraîchir à une
nouvelle version d'armature, depuis la racine de ce dépôt (`<armature>` : chemin du dépôt
armature) :

```bash
rm -rf ci/fixtures/projects/forecast-toy ci/fixtures/charts/forecast-toy-pipeline
cp -r <armature>/examples/forecast-toy/deploy/platform ci/fixtures/projects/forecast-toy
mkdir -p ci/fixtures/charts/forecast-toy-pipeline/charts
(cd <armature>/examples/forecast-toy/helm/forecast-toy-pipeline \
  && cp -r Chart.yaml files templates values.schema.json values.yaml "$OLDPWD/ci/fixtures/charts/forecast-toy-pipeline/")
cp -r <armature>/helm/armature-pipeline ci/fixtures/charts/forecast-toy-pipeline/charts/
```

La déclaration ne se modifie pas ici : un écart se corrige dans le template armature.
