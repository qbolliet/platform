{{- /*
Fonctions du chart PostgreSQL. Les contrôles arrêtent le rendu : une valeur manquante ou
incohérente livrerait un Cluster que les projets ne sauraient pas joindre.
*/ -}}

{{- /* Bloc `services.postgresql` du fichier d'instance, contrôlé. */ -}}
{{- define "postgresql.service" -}}
{{- $service := required "platform.services.postgresql : valeurs transmises par l'application racine requises" (get (.Values.platform.services | default dict) "postgresql") -}}
{{- $expected := printf "%s-rw" .Release.Name -}}
{{- if ne ($service.address | default "") $expected -}}
{{- fail (printf "services.postgresql.address : %s attendu (Service d'écriture du Cluster, nommé par la release), trouvé %s" $expected ($service.address | default "rien")) -}}
{{- end -}}
{{- $_ := required "services.postgresql.storage : taille du volume requise (par exemple 20Gi)" $service.storage -}}
{{- toYaml $service -}}
{{- end -}}

{{- /* Secret des clés S3 de l'instance, lu par la sauvegarde. */ -}}
{{- define "postgresql.s3Secret" -}}
{{- required "s3.secretName : secret des clés S3 des services requis dans le fichier d'instance" .Values.platform.s3.secretName -}}
{{- end -}}

{{- /* Vrai quand MLflow est déployé par la plateforme : son rôle et ses bases sont alors ici. */ -}}
{{- define "postgresql.mlflowManaged" -}}
{{- $mlflow := get (.Values.platform.services | default dict) "mlflow" | default dict -}}
{{- if eq ($mlflow.mode | default "") "managed" }}true{{ end -}}
{{- end -}}

{{- /*
Rôles réalisés : ceux des projets, puis celui de MLflow. Sortie : JSON {"roles": [...]}.
Chaque rôle porte name, access, connectionLimit, passwordSecret, project.
*/ -}}
{{- define "postgresql.roles" -}}
{{- $roles := list -}}
{{- range $role := .Values.declarations.roles -}}
{{- if not $role.passwordSecret -}}
{{- fail (printf "projet %s, rôle %s : passwordSecret requis, l'opérateur y lit le mot de passe" $role.project $role.name) -}}
{{- end -}}
{{- if eq $role.name $.Values.mlflow.role -}}
{{- fail (printf "projet %s, rôle %s : nom réservé à MLflow" $role.project $role.name) -}}
{{- end -}}
{{- $roles = append $roles $role -}}
{{- end -}}
{{- if include "postgresql.mlflowManaged" . -}}
{{- $secret := required "services.mlflow.databaseSecret : secret du rôle PostgreSQL de MLflow requis" (get .Values.platform.services "mlflow").databaseSecret -}}
{{- $roles = append $roles (dict "name" .Values.mlflow.role "access" "owner" "connectionLimit" .Values.mlflow.connectionLimit "passwordSecret" $secret "project" "mlflow") -}}
{{- end -}}
{{- toJson (dict "roles" $roles) -}}
{{- end -}}

{{- /* Bases réalisées : celles des projets, puis celles de MLflow. Sortie : JSON {"databases": [...]}. */ -}}
{{- define "postgresql.databases" -}}
{{- $databases := list -}}
{{- range $database := .Values.declarations.databases -}}
{{- if has $database.name $.Values.mlflow.databases -}}
{{- fail (printf "projet %s, base %s : nom réservé à MLflow" $database.project $database.name) -}}
{{- end -}}
{{- $databases = append $databases $database -}}
{{- end -}}
{{- if include "postgresql.mlflowManaged" . -}}
{{- range $name := .Values.mlflow.databases -}}
{{- $databases = append $databases (dict "name" $name "owner" $.Values.mlflow.role "project" "mlflow") -}}
{{- end -}}
{{- end -}}
{{- toJson (dict "databases" $databases) -}}
{{- end -}}

{{- /* Nom Kubernetes d'une ressource propre à une base : les noms SQL admettent `_`. */ -}}
{{- define "postgresql.databaseResourceName" -}}
{{- printf "%s-%s" .release (.name | replace "_" "-") -}}
{{- end -}}

{{- /* Référence complète de l'image : étiquette lisible, condensat qui la rend immuable. */ -}}
{{- define "postgresql.image" -}}
{{- printf "%s:%s@%s" .Values.image.repository .Values.image.tag .Values.image.digest -}}
{{- end -}}

{{- /* Étiquettes communes. */ -}}
{{- define "postgresql.labels" -}}
app.kubernetes.io/name: postgresql
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/part-of: platform
{{- end -}}
