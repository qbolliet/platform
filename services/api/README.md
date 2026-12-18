# API

API GraphQL de lecture, commune aux projets qui veulent exposer leurs résultats. Facultative.
Chart à écrire ici.

**Cible** : le chart publié `dashboard-template-api`, en dépendance, configuré à partir de
`declarations.catalogs`. Chaque catalogue donne `database` (base des métadonnées), `dataPath`
(fichiers S3) et, au besoin, `schemas` et `postgres` (`existingSecret`, `userKey`,
`passwordKey` : secret du rôle en lecture seule, aux clés `catalogs.<nom>.postgres.*` du chart).
Seuls y figurent les projets activés qui déclarent un bloc `api` ; les autres n'ont rien à
faire. L'API lit avec un rôle PostgreSQL en lecture seule.

**En mode `external`** : renseigner `address`. Les catalogues se déclarent alors dans cette API,
hors de ce dépôt.
