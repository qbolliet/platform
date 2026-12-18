# Ajout d'un projet

Deux gestes : copier un dossier, ajouter une ligne.

🔶 signale une commande qui modifie le cluster : elle se relit avant d'être lancée.

## 1. Copier le dossier

```bash
PROJET=mon-projet
cp -r ../$PROJET/deploy/platform projects/$PROJET
```

Le dossier contient un `project.yaml` au [format du contrat](contrat-projet.md). Il ne se
retouche pas ici : une correction se fait dans le projet, puis le dossier est recopié. Contrôle
de la copie, à tout moment :

```bash
diff -r ../$PROJET/deploy/platform projects/$PROJET
```

## 2. Activer le projet

Dans `instances/<instance>/instance.yaml`, sous `projects` :

```yaml
projects:
  mon-projet: {environments: {cloud: {imageTag: sha-1a2b3c4}}}
```

| Clé d'un environnement | Rôle |
|---|---|
| `imageTag` | étiquette immuable de l'image (`sha-…` ou `X.Y.Z`), requise si le projet lit `${image.tag}` |
| `components` | composants à déployer ; absent : tous ceux de l'environnement |
| `versions` | version de chart par composant, à la place de celle du projet |
| `sync` | `manual` ou `automatic`, à la place du choix du projet |

`{}` suffit quand rien n'est à préciser.

## 3. Vérifier, puis déployer

1. Lancer la [CI locale](../README.md#ci-locale). Les Applications du projet apparaissent dans
   `build/rendered/<instance>/applications/`.
2. Créer les secrets que le projet attend ([`bootstrap/secrets.md`](../bootstrap/secrets.md)) 🔶.
3. Si PostgreSQL n'est pas déployé par la plateforme, créer dans le service existant les bases
   et les rôles déclarés par le projet 🔶 :

   ```bash
   yq '(.environments[].databases[].name, .roles[].name)' projects/$PROJET/project.yaml
   ```

4. PR, CI verte, fusion. L'application racine crée les Applications ; celles qui sont `manual`
   ne déploient rien.
5. `argocd app diff <application>`, puis `argocd app sync <application>` 🔶.

## Désactiver un projet

Retirer sa ligne du fichier d'instance ne supprime rien sur le cluster : l'Application reste en
place, sans être mise à jour. Après vérification :

1. supprimer l'Application avec `kubectl delete application <application>` 🔶, qui laisse ses
   ressources en place. Ne pas utiliser `argocd app delete`, qui les supprime en cascade par
   défaut ;
2. supprimer ces ressources si elles ne servent plus 🔶.
