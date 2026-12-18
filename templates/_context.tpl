{{- /*
Fonctions communes du chart racine : lecture des fichiers du dépôt, noms d'hôte, variables
d'instance et inventaire de ce qui est activé.

Convention : `platform.context` ne renvoie rien, il remplit le dictionnaire `context` reçu.
Un gabarit Helm ne renvoie que du texte ; écrire dans un dictionnaire évite de convertir
l'inventaire en YAML à chaque appel.
*/ -}}

{{- /* Lecture d'un fichier YAML du dépôt. Entrée : root, path. Sortie : contenu YAML. */ -}}
{{- define "platform.read" -}}
{{- $content := .root.Files.Get .path -}}
{{- if not $content -}}
{{- fail (printf "%s : fichier absent ou vide" .path) -}}
{{- end -}}
{{- $parsed := fromYaml $content -}}
{{- if hasKey $parsed "Error" -}}
{{- fail (printf "%s : YAML invalide (%s)" .path $parsed.Error) -}}
{{- end -}}
{{- $content -}}
{{- end -}}

{{- /* Nom d'hôte public, d'après le modèle de l'instance. Entrée : instance, name. */ -}}
{{- define "platform.host" -}}
{{- .instance.hostPattern
      | replace "${namespace}" .instance.namespace
      | replace "${domain}" .instance.domain
      | replace "${name}" .name -}}
{{- end -}}

{{- /*
Remplacement des variables `${...}` dans un arbre de valeurs. Entrée : value, variables, where
(emplacement cité dans l'erreur). Sortie : JSON. Une variable inconnue arrête le rendu : la
laisser passer livrerait une valeur fausse au chart.
*/ -}}
{{- define "platform.interpolate" -}}
{{- $json := toJson .value -}}
{{- range $name, $value := .variables -}}
{{- $escaped := toJson $value | trimPrefix "\"" | trimSuffix "\"" -}}
{{- $json = replace (printf "${%s}" $name) $escaped $json -}}
{{- end -}}
{{- $unknown := regexFind "\\$\\{[^}]*\\}?" $json -}}
{{- if $unknown -}}
{{- fail (printf "%s : variable %s inconnue, ou non fournie par l'instance" .where $unknown) -}}
{{- end -}}
{{- $json -}}
{{- end -}}

{{- /* Variables communes à tous les projets. Entrée : instance, variables (à remplir). */ -}}
{{- define "platform.instanceVariables" -}}
{{- $instance := .instance -}}
{{- $variables := .variables -}}
{{- $_ := set $variables "namespace" $instance.namespace -}}
{{- $_ := set $variables "domain" $instance.domain -}}
{{- $_ := set $variables "ingress.className" $instance.ingress.className -}}
{{- range $key := list "bucket" "endpoint" "region" -}}
{{- $_ := set $variables (printf "s3.%s" $key) (get $instance.s3 $key) -}}
{{- end -}}
{{- range $name, $registry := $instance.registries.charts -}}
{{- $_ := set $variables (printf "registries.charts.%s" $name) $registry.url -}}
{{- end -}}
{{- range $name, $url := $instance.registries.images -}}
{{- $_ := set $variables (printf "registries.images.%s" $name) $url -}}
{{- end -}}
{{- /* Un service désactivé n'expose aucune variable : s'en servir arrête le rendu */ -}}
{{- range $name, $service := $instance.services -}}
{{- if ne $service.mode "disabled" -}}
{{- range $key := list "address" "secretName" "version" "serviceAccount" -}}
{{- if hasKey $service $key -}}
{{- $_ := set $variables (printf "services.%s.%s" $name $key) (get $service $key) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- /*
Enregistrement d'un nom unique. Entrée : registry, key, owner, what. Deux propriétaires pour un
même nom arrêtent le rendu : ils écraseraient les ressources l'un de l'autre.
*/ -}}
{{- define "platform.claim" -}}
{{- if hasKey .registry .key -}}
{{- fail (printf "%s %s déclaré deux fois : %s et %s" .what .key (get .registry .key) .owner) -}}
{{- end -}}
{{- $_ := set .registry .key .owner -}}
{{- end -}}

{{- /*
Inventaire de l'instance. Entrée : root, context (à remplir). Clés remplies :
- instance : contenu du fichier d'instance ;
- deployments : un élément par composant activé ;
- databases, roles, secrets, catalogs : déclarations des seuls environnements activés,
  destinées aux services qui les réalisent.
*/ -}}
{{- define "platform.context" -}}
{{- $root := .root -}}
{{- $context := .context -}}
{{- $instanceName := required "instance : nom requis (--set instance=<nom>)" $root.Values.instance -}}
{{- $instance := include "platform.read" (dict "root" $root "path" (printf "instances/%s/instance.yaml" $instanceName)) | fromYaml -}}
{{- if ne (int $instance.schemaVersion) 1 -}}
{{- fail (printf "instances/%s/instance.yaml : schemaVersion 1 attendu" $instanceName) -}}
{{- end -}}
{{- $common := dict -}}
{{- include "platform.instanceVariables" (dict "instance" $instance "variables" $common) -}}

{{- $deployments := list -}}
{{- $databases := list -}}
{{- $roles := list -}}
{{- $secrets := list -}}
{{- $catalogs := dict -}}
{{- $releaseOwners := dict -}}
{{- $hostOwners := dict $instance.argocd.host "argocd" -}}
{{- $databaseOwners := dict -}}
{{- $roleOwners := dict -}}
{{- $secretOwners := dict -}}
{{- $catalogOwners := dict -}}
{{- range $name, $service := $instance.services -}}
{{- if eq $service.mode "managed" -}}
{{- include "platform.claim" (dict "registry" $releaseOwners "key" $name "owner" (printf "service %s" $name) "what" "Release") -}}
{{- with $service.host -}}
{{- include "platform.claim" (dict "registry" $hostOwners "key" . "owner" (printf "service %s" $name) "what" "Nom d'hôte") -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- range $projectName, $activation := $instance.projects -}}
{{- $projectPath := printf "projects/%s/project.yaml" $projectName -}}
{{- $project := include "platform.read" (dict "root" $root "path" $projectPath) | fromYaml -}}
{{- if ne (int $project.contractVersion) 1 -}}
{{- fail (printf "%s : contractVersion 1 attendu" $projectPath) -}}
{{- end -}}
{{- if ne $project.name $projectName -}}
{{- fail (printf "%s : name doit être égal au nom du dossier" $projectPath) -}}
{{- end -}}
{{- $projectSecrets := dict -}}

{{- range $environmentName, $selectionOrNull := $activation.environments -}}
{{- $selection := $selectionOrNull | default dict -}}
{{- $where := printf "projet %s, environnement %s" $projectName $environmentName -}}
{{- $environment := get $project.environments $environmentName -}}
{{- if not $environment -}}
{{- fail (printf "%s : environnement absent de %s" $where $projectPath) -}}
{{- end -}}
{{- $variables := merge (dict "project" $projectName "environment" $environmentName) $common -}}
{{- with $selection.imageTag -}}
{{- if not (regexMatch "^(sha-[0-9a-f]{7,40}|v?[0-9]+\\.[0-9]+\\.[0-9]+)$" .) -}}
{{- fail (printf "%s : étiquette d'image immuable attendue (sha-… ou X.Y.Z), trouvé %s" $where .) -}}
{{- end -}}
{{- $_ := set $variables "image.tag" . -}}
{{- end -}}
{{- $selected := $selection.components | default (keys $environment.components | sortAlpha) -}}
{{- range $componentName := keys ($selection.versions | default dict) -}}
{{- if not (has $componentName $selected) -}}
{{- fail (printf "%s : versions cite un composant non activé, %s" $where $componentName) -}}
{{- end -}}
{{- end -}}

{{- range $componentName := $selected -}}
{{- $label := printf "%s, composant %s" $where $componentName -}}
{{- $component := get $project.components $componentName -}}
{{- $placement := get $environment.components $componentName -}}
{{- if not (and $component $placement) -}}
{{- fail (printf "%s : composant absent de %s" $label $projectPath) -}}
{{- end -}}
{{- range $service := $component.requires -}}
{{- if eq (get $instance.services $service).mode "disabled" -}}
{{- fail (printf "%s : service requis désactivé, %s" $label $service) -}}
{{- end -}}
{{- end -}}
{{- $registryName := $component.chart.registry | default "default" -}}
{{- $registry := get $instance.registries.charts $registryName -}}
{{- if not $registry -}}
{{- fail (printf "%s : registre de charts inconnu de l'instance, %s" $label $registryName) -}}
{{- end -}}
{{- include "platform.claim" (dict "registry" $releaseOwners "key" $placement.release "owner" $label "what" "Release") -}}
{{- $componentVariables := deepCopy $variables -}}
{{- with $placement.host -}}
{{- include "platform.claim" (dict "registry" $hostOwners "key" . "owner" $label "what" "Nom d'hôte") -}}
{{- $_ := set $componentVariables "host" (include "platform.host" (dict "instance" $instance "name" .)) -}}
{{- end -}}
{{- $valueFiles := list -}}
{{- range $file := $placement.valueFiles -}}
{{- $path := printf "projects/%s/%s" $projectName $file -}}
{{- if not ($root.Files.Get $path) -}}
{{- fail (printf "%s : fichier de valeurs absent ou vide, %s" $label $path) -}}
{{- end -}}
{{- $valueFiles = append $valueFiles $path -}}
{{- end -}}
{{- /* Valeurs de l'environnement prioritaires sur celles du composant */ -}}
{{- $tree := mergeOverwrite (deepCopy ($component.instanceValues | default dict)) (deepCopy ($placement.instanceValues | default dict)) -}}
{{- $instanceValues := include "platform.interpolate" (dict "value" $tree "variables" $componentVariables "where" $label) | fromJson -}}
{{- $deployments = append $deployments (dict
      "name" (printf "%s-%s-%s" $projectName $componentName $environmentName)
      "project" $projectName
      "component" $componentName
      "environment" $environmentName
      "repository" $registry.url
      "chart" $component.chart.name
      "version" (get ($selection.versions | default dict) $componentName | default $component.chart.version)
      "release" $placement.release
      "valueFiles" $valueFiles
      "instanceValues" $instanceValues
      "sync" ($selection.sync | default $environment.sync | default "manual")
      "prune" ($environment.prune | default false)) -}}
{{- /* Secrets lus par ce composant dans cet environnement, comptés une fois par projet */ -}}
{{- range $secret := $project.secrets -}}
{{- if and (has $componentName ($secret.components | default (list $componentName)))
           (has $environmentName ($secret.environments | default (list $environmentName)))
           (not (hasKey $projectSecrets $secret.name)) -}}
{{- $_ := set $projectSecrets $secret.name true -}}
{{- include "platform.claim" (dict "registry" $secretOwners "key" $secret.name "owner" $projectName "what" "Secret") -}}
{{- $secrets = append $secrets (dict "name" $secret.name "project" $projectName "keys" $secret.keys) -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- $projectRoles := list -}}
{{- range $role := $project.roles -}}
{{- $projectRoles = append $projectRoles $role.name -}}
{{- end -}}
{{- $environmentDatabases := list -}}
{{- range $database := $environment.databases -}}
{{- if not (has $database.owner $projectRoles) -}}
{{- fail (printf "%s : rôle propriétaire non déclaré, %s" $where $database.owner) -}}
{{- end -}}
{{- include "platform.claim" (dict "registry" $databaseOwners "key" $database.name "owner" $where "what" "Base") -}}
{{- $environmentDatabases = append $environmentDatabases $database.name -}}
{{- $databases = append $databases (dict "name" $database.name "owner" $database.owner "project" $projectName "environment" $environmentName) -}}
{{- end -}}
{{- with $environment.api -}}
{{- range $catalogName, $catalog := .catalogs -}}
{{- if not (has $catalog.database $environmentDatabases) -}}
{{- fail (printf "%s : catalogue %s, base non déclarée, %s" $where $catalogName $catalog.database) -}}
{{- end -}}
{{- /* Compte de lecture de l'API : secret d'un rôle en lecture seule, ou secret déclaré par le
projet. Un secret d'écriture donnerait à l'API plus de droits qu'il ne lui en faut */ -}}
{{- with $catalog.postgres -}}
{{- $readSecrets := list -}}
{{- range $role := $project.roles -}}
{{- if eq $role.access "read" }}{{ $readSecrets = append $readSecrets $role.passwordSecret }}{{ end -}}
{{- end -}}
{{- range $secret := $project.secrets }}{{ $readSecrets = append $readSecrets $secret.name }}{{ end -}}
{{- if not (has .existingSecret $readSecrets) -}}
{{- fail (printf "%s : catalogue %s, secret de lecture ni rôle access: read ni secret déclaré, %s" $where $catalogName .existingSecret) -}}
{{- end -}}
{{- end -}}
{{- include "platform.claim" (dict "registry" $catalogOwners "key" $catalogName "owner" $where "what" "Catalogue de l'API") -}}
{{- $_ := set $catalogs $catalogName (include "platform.interpolate" (dict "value" $catalog "variables" $variables "where" $where) | fromJson) -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- range $role := $project.roles -}}
{{- include "platform.claim" (dict "registry" $roleOwners "key" $role.name "owner" $projectName "what" "Rôle") -}}
{{- $roles = append $roles (merge (dict "project" $projectName) (omit $role "description")) -}}
{{- end -}}
{{- end -}}

{{- $_ := set $context "instance" $instance -}}
{{- $_ := set $context "deployments" $deployments -}}
{{- $_ := set $context "databases" $databases -}}
{{- $_ := set $context "roles" $roles -}}
{{- $_ := set $context "secrets" $secrets -}}
{{- $_ := set $context "catalogs" $catalogs -}}
{{- end -}}

{{- /*
Politique de synchronisation. Entrée : sync, prune. Manuelle : ArgoCD signale l'écart sans rien
appliquer. Automatique : il revient seul à l'état du dépôt, et n'élague que si c'est demandé.
*/ -}}
{{- define "platform.syncPolicy" -}}
{{- if eq .sync "automatic" }}
automated:
  selfHeal: true
  prune: {{ .prune }}
{{- end }}
syncOptions:
  - CreateNamespace=false
{{- end -}}
