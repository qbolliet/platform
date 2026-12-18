# Contrat de projet

Un projet se déclare à la plateforme par un dossier, `deploy/platform/` dans son propre dépôt,
copié **sans modification** dans `projects/<projet>/`. Ce dossier dit ce que le projet est et ce
dont il a besoin. Il ne dit jamais où il est déployé.

```
project.yaml      déclaration, au format décrit ici
values/*.yaml     fichiers de valeurs Helm cités par project.yaml (noms libres)
```

Le format est décrit par [`schemas/project.schema.json`](../schemas/project.schema.json), que la
CI applique à chaque projet. Rien n'y est propre à `armature` : tout chart Helm publié convient.

## Exemple minimal

```yaml
contractVersion: 1
name: mon-site
components:
  site:
    chart: {name: mon-site, version: 1.4.0}
    instanceValues:
      container: "${registries.images.default}/site:${image.tag}"
      public: {fqdn: "${host}", class: "${ingress.className}"}
environments:
  prod:
    components:
      site: {release: site, host: www, valueFiles: [values/prod.yaml]}
```

`container` et `public.fqdn` sont les noms de valeurs du chart de ce projet. La plateforme ne
les connaît pas : elle remplace seulement les variables.

## Champs

| Champ | Contenu |
|---|---|
| `contractVersion` | version du format : `1` |
| `name` | nom du projet, égal au nom du dossier |
| `components.<nom>` | partie déployable : `chart` (`name`, `version` exacte, `registry` facultatif), `requires`, `instanceValues`. Un frontend est un composant comme un autre |
| `components.<nom>.requires` | services indispensables : `postgresql`, `mlflow`, `argo-workflows`, `external-secrets`, `api`, `portal`. Le rendu échoue si l'un d'eux est désactivé |
| `environments.<nom>.components.<nom>` | `release` (nom Helm, dont dépendent les noms des ressources), `host` (nom court d'exposition web), `valueFiles` (du moins au plus prioritaire), `instanceValues` (prioritaires sur celles du composant) |
| `environments.<nom>.sync`, `prune` | `manual` (défaut) ou `automatic` ; élagage, faux par défaut |
| `environments.<nom>.databases` | bases PostgreSQL : `name`, `owner` (un rôle déclaré) |
| `environments.<nom>.api.catalogs` | **facultatif** : catalogues exposés à l'API, avec `database`, `dataPath`, `schemas` et `postgres` (compte de lecture, ci-dessous) |
| `roles` | rôles PostgreSQL : `name`, `access` (`owner` ou `read`), `connectionLimit`, `passwordSecret` |
| `secrets` | secrets attendus : `name`, `keys`, et au besoin `components` et `environments` qui les lisent. Jamais de valeur |

`databases`, `roles`, `secrets` et `api` sont transmis aux services PostgreSQL, External Secrets
et API quand la plateforme les déploie (`managed`). Sinon, ils servent de liste de ce qu'il faut
créer à la main.

### Compte de lecture d'un catalogue exposé

L'API lit chaque catalogue avec un rôle PostgreSQL en lecture seule. `postgres` nomme le secret
de ce compte et ses clés :

```yaml
api:
  catalogs:
    exemple_serving:
      database: exemple_serving
      dataPath: "s3://${s3.bucket}/exemple/serving/"
      schemas: [previsions]
      postgres: {existingSecret: exemple-reader-password, userKey: username, passwordKey: password}
```

`existingSecret` doit être le `passwordSecret` d'un rôle `access: read` du projet, ou un secret
qu'il déclare : le rendu échoue sinon, pour que l'API ne reçoive jamais le compte d'écriture.
`userKey` et `passwordKey` valent par défaut `username` et `password`, les clés du secret que
l'opérateur PostgreSQL tient pour un rôle. Sans `postgres`, le service API choisit lui-même son
compte.

## Valeurs d'instance

Un chart reçoit les valeurs d'instance aux noms **qu'il a lui-même choisis**. Le projet écrit
dans `instanceValues` l'arbre de valeurs de son chart, avec des variables `${…}` :

| Variable | Valeur |
|---|---|
| `${project}`, `${environment}` | nom du projet, de l'environnement |
| `${namespace}`, `${domain}` | namespace et domaine public |
| `${host}` | nom d'hôte complet, calculé depuis `host` et le modèle de l'instance |
| `${ingress.className}` | classe d'Ingress |
| `${image.tag}` | étiquette d'image choisie par l'instance pour cet environnement |
| `${registries.images.<nom>}`, `${registries.charts.<nom>}` | registres d'images et de charts (`default` existe toujours) |
| `${s3.bucket}`, `${s3.endpoint}`, `${s3.region}` | stockage objet ; point d'accès sans `https://` |
| `${services.<service>.<champ>}` | `address`, `secretName`, `version` ou `serviceAccount` d'un service activé, si l'instance les renseigne |

Règles :

- La liste est fermée. Une variable inconnue, ou que l'instance ne renseigne pas, **arrête le
  rendu** : aucune valeur fausse ne parvient au cluster.
- Les variables ne sont remplacées que dans `instanceValues` et `api`. Un `${…}` écrit dans un
  fichier de valeurs reste tel quel.
- Ordre de priorité, du plus faible au plus fort : valeurs par défaut du chart, `valueFiles`,
  `instanceValues` du composant, `instanceValues` de l'environnement.
- Une valeur qui varie d'une instance à l'autre va dans `instanceValues` ; celle qui ne dépend
  que du projet ou de l'environnement va dans un fichier de valeurs.

## Ce que le projet doit garantir

- **Rendu sans cluster** : aucune lecture par `lookup`, aucune valeur tirée au hasard. ArgoCD
  rend les charts sans accès au cluster, et une valeur aléatoire changerait à chaque fois.
- **Image indépendante de l'instance** : ni bucket ni namespace dans l'image. Ils arrivent au
  déploiement, par les valeurs.
- **Noms préfixés** par le projet sur toute ressource partagée : secrets, bases, rôles, préfixe
  S3, expériences MLflow.
- **Environnements qui cohabitent** : ils partagent le namespace. Releases, noms d'hôte, bases
  et noms de ressources doivent différer. Le rendu échoue si deux composants partagent une
  release, un nom d'hôte ou une base, et la CI si deux Applications créent la même ressource.

## Faire évoluer le format

Un champ facultatif s'ajoute sans changer `contractVersion`. Un changement qui rend invalide un
dossier existant impose une nouvelle version, et le chart racine accepte alors les deux le temps
de mettre à jour les projets.
