# External Secrets

Alimentation des secrets depuis un coffre, par l'opérateur External Secrets. Chart à écrire ici.
L'opérateur lui-même s'installe hors de ce dépôt : il demande des droits hors du namespace.

**Cible** : un `SecretStore` limité au namespace, et un `ExternalSecret` par élément de
`declarations.secrets`, de même nom et de mêmes clés. Les valeurs restent dans le coffre.

À décider avant de l'écrire :

- **l'authentification au coffre** : par le compte de service du namespace si le coffre le
  permet ; sinon par un jeton, seul secret encore créé à la main, qui expire et se renouvelle ;
- **le chemin de chaque secret** dans le coffre, par exemple `<projet>/<secret>` ;
- **l'adoption des secrets existants** : `creationPolicy: Owner` fait de l'`ExternalSecret` le
  propriétaire du secret cible. Ce comportement est à vérifier sur la version installée ; à
  défaut, commencer par `Merge`, puis passer à `Owner` une fois les valeurs vérifiées.

Version de l'API installée :

```bash
kubectl get crd externalsecrets.external-secrets.io -o jsonpath='{.spec.versions[*].name}'
```
