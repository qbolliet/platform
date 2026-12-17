# MLflow

Suivi des calculs et registre de modèles. Chart à écrire ici.

**Cible** : un serveur unique pour tous les projets, sans état propre : métadonnées dans une base
du PostgreSQL partagé, artefacts sur le bucket de l'instance. Chaque projet préfixe ses
expériences par son nom.

**En mode `external`** : `address` est l'adresse **interne** au cluster, que les pods joignent
sans passer par l'Ingress. Chaque projet la lit dans son propre secret, avec ses identifiants.
