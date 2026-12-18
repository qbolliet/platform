# PostgreSQL

Métadonnées des catalogues DuckLake et de MLflow. Chart à écrire ici.

**Cible** : un `Cluster` CloudNativePG partagé par les projets, synchronisé sans élagage ni
suppression en cascade, avec :

- une ressource `Database` par base de `declarations.databases`, en `databaseReclaimPolicy:
  retain` : la base survit à la suppression de sa ressource ;
- un rôle géré (`spec.managed.roles`) par élément de `declarations.roles`, mot de passe dans le
  secret `passwordSecret`. `access: owner` possède les bases, `access: read` ne fait que lire ;
- des sauvegardes continues vers le bucket de l'instance (archivage WAL et `ScheduledBackup`). Le
  mécanisme dépend de la version de l'opérateur : à partir de la 1.26, c'est le plugin Barman
  Cloud plutôt que `barmanObjectStore`. Version à lire sur le cluster :

  ```bash
  kubectl get deployment -A -l app.kubernetes.io/name=cloudnative-pg -o jsonpath='{..image}'
  ```

**En mode `external`** : les bases et les rôles déclarés par les projets se créent à la main.
Chaque projet lit l'adresse et le compte dans son propre secret. Les pods du namespace doivent
pouvoir joindre le serveur.
