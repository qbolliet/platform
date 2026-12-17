# Changement de namespace, de bucket ou d'hébergeur git

Le changement se fait en trois temps : le fichier, les secrets, les données. Le plus sûr est de
créer une **seconde instance** à côté de la première, puis d'arrêter l'ancienne : rien n'est
perdu tant que la nouvelle n'est pas validée.

🔶 signale une commande qui modifie le cluster ou les données.

## Avant de commencer

L'image de chaque projet ne doit contenir ni bucket ni namespace. Celle de `trade-analysis`
contient encore son bucket, dans sa configuration Kedro. Tant que le projet ne l'a pas corrigé,
changer de bucket ne suffit pas : son pipeline continuerait d'écrire dans l'ancien.

## 1. Le fichier

Créer l'instance selon [Nouvelle instance](nouvelle-instance.md), avec le nouveau `namespace` et,
selon le cas, `s3`, `domain`, `hostPattern` et `git`. Garder les environnements en
synchronisation `manual`.

Un changement d'hébergeur git **seul** ne demande ni secret ni copie de données : modifier
`git.url`, pousser sur le nouveau dépôt, puis réappliquer le projet et la racine
([amorçage](amorcage.md), étape 3) 🔶.

## 2. Les secrets

Dans le nouveau namespace, amorcer ArgoCD, puis créer chaque secret attendu
([`bootstrap/secrets.md`](../bootstrap/secrets.md)) 🔶. Ne pas recopier les anciens secrets tels
quels : les adresses de PostgreSQL et de MLflow, les clés S3 et les comptes peuvent avoir changé.

## 3. Les données

### Départ de zéro

Créer des bases vides et partir d'un préfixe S3 vide. Les deux vont **ensemble** : un registre de
fraîcheur conservé sur S3 à côté d'une base vide ferait croire que tout est déjà calculé.

### Reprise des données

1. **Arrêter les écritures** dans l'ancien namespace : suspendre les planifications et attendre
   la fin des exécutions 🔶. Ne plus les relancer ensuite.
2. **Sauvegarder chaque base**, depuis un pod qui joint l'ancien PostgreSQL. La version de
   `pg_dump` doit être au moins celle du serveur.

   ```bash
   PROJET=trade-analysis
   for base in $(yq '.environments.cloud.databases[].name' projects/$PROJET/project.yaml); do
     pg_dump --format=custom --no-owner --file="$base.dump" "$base"
   done
   ```

3. **Restaurer** dans des bases vides du nouveau PostgreSQL, avec le rôle propriétaire 🔶 :

   ```bash
   pg_restore --no-owner --role=<rôle propriétaire> --exit-on-error --dbname="$base" "$base.dump"
   ```

4. **Copier les fichiers S3** si le bucket change 🔶. Sans `--remove`, `mc mirror` n'efface rien
   à l'arrivée :

   ```bash
   mc mirror <alias>/<ancien bucket>/<préfixe du projet> <alias>/<nouveau bucket>/<préfixe du projet>
   ```

5. **Corriger l'emplacement des catalogues** si le bucket change 🔶. Un catalogue DuckLake
   enregistre son chemin S3 dans ses métadonnées : sans correction, il lirait encore l'ancien
   bucket. Essayer d'abord sur une copie de la base, et vérifier que les tables se lisent.

   ```sql
   SELECT key, value FROM ducklake_metadata WHERE key = 'data_path';
   UPDATE ducklake_metadata
      SET value = replace(value, 's3://<ancien bucket>/', 's3://<nouveau bucket>/')
    WHERE key = 'data_path';
   ```

6. **Comparer** avant et après : nombre de lignes par table, dernier instantané de chaque
   catalogue, nombre et taille des fichiers du préfixe S3.

MLflow suit la même méthode si son historique est à garder : sa base, puis ses artefacts.

## 4. Bascule

1. Synchroniser les Applications de la nouvelle instance, une à une 🔶. Le pré-vol d'un pipeline
   vérifie secrets, bases et S3 avant toute modification.
2. Lancer une exécution et contrôler son résultat.
3. Arrêter l'ancienne instance : supprimer sa racine, puis ses Applications, avec `kubectl delete
   application` 🔶, et enfin leurs ressources.
4. Garder les anciennes données jusqu'à la validation, puis retirer l'ancien fichier d'instance.
