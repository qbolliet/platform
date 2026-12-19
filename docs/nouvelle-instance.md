# Nouvelle instance

Pour installer ta propre plateforme, ou une seconde, un seul fichier est à écrire.

## Prérequis

- Un namespace Kubernetes où tu as le rôle `admin`, sur un cluster qui possède déjà les CRD
  d'ArgoCD (`applications`, `appprojects`).
- Un bucket S3, et un domaine dont les noms d'hôte arrivent à l'Ingress du cluster.
- Un dépôt git que le cluster peut lire sans identifiants : une copie de celui-ci.

## Étapes

1. Copier ce dépôt (fork ou miroir).
2. Créer le fichier d'instance à partir de l'existant, puis le modifier en entier :

   ```bash
   INSTANCE=mon-instance
   mkdir instances/$INSTANCE
   cp instances/ssp-cloud/instance.yaml instances/$INSTANCE/instance.yaml
   ```

   [`schemas/instance.schema.json`](../schemas/instance.schema.json) décrit chaque champ. Les
   points à regarder de près :

   | Champ | À savoir |
   |---|---|
   | `hostPattern` | les noms d'hôte produits doivent être couverts par le certificat du domaine |
   | `ingress.allowFrom` | origines du contrôleur d'Ingress, si le cluster isole les pods par des NetworkPolicy ; sur Onyxia, celles des services qu'il lance (`kubectl get networkpolicy -o yaml`) |
   | `ingress.publishesStatus` | `false` si `kubectl get ingress` ne montre jamais d'adresse (cas du SSP Cloud) : sans lui, ArgoCD laisse les Applications qui portent un Ingress en « Progressing » |
   | `git` | adresse et branche de **ta** copie : ArgoCD ne lit qu'elle |
   | `registries` | les registres publics d'origine conviennent pour les projets que tu ne publies pas toi-même |
   | `services` | voir le [choix des services](../services/README.md) |
   | `projects` | commencer par `{}` pour n'installer qu'ArgoCD |

3. Supprimer ce qui est propre à l'installation d'origine, `instances/ssp-cloud/`, et remplacer
   `ssp-cloud` par `mon-instance` dans les commandes des runbooks.
4. Lancer la [CI locale](../README.md#ci-locale), puis pousser.
5. Suivre l'[amorçage](amorcage.md).

ArgoCD peut aussi être fourni autrement que par le chart de `bootstrap/argocd/`. Il suffit alors
de créer le projet et l'application racine (étape 3 de l'amorçage), dans un namespace que cette
instance d'ArgoCD surveille.

## Plusieurs instances dans un même dépôt

Elles partagent les projets et les services, et chacune a sa propre racine. Un projet peut être
activé dans plusieurs instances, avec des versions différentes.

**Une base et ses fichiers S3 n'ont jamais deux pipelines qui écrivent** : la maintenance de l'un
supprimerait des fichiers que l'autre lit encore. Deux instances qui partagent un bucket et une
base n'activent donc jamais toutes deux le pipeline d'un même environnement. La seconde peut se
limiter à un composant de lecture (`components: [dashboard]`).
