# External Secrets de trade-analysis (brouillons inactifs)

`external-secrets.yaml` déclare un `ExternalSecret` par secret du projet. Les noms et les clés
sont ceux que lisent aujourd'hui le backend et le frontend. Les valeurs viendraient du Vault
du SSP Cloud par le `SecretStore` `vault` (`bootstrap/external-secrets/`).

**Inactif** : aucune Application ne pointe sur ce dossier et personne ne l'applique. Les
secrets actuels, créés à la main, restent en service. Conditions et étapes d'activation :
`bootstrap/secrets.md`.
