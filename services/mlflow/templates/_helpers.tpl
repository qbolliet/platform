{{- /*
Fonctions du chart MLflow. Les contrôles arrêtent le rendu : une adresse ou un secret
incohérent livrerait un serveur que les projets ne sauraient pas joindre.
*/ -}}

{{- /* Bloc `services.mlflow` du fichier d'instance, contrôlé. */ -}}
{{- define "mlflow.service" -}}
{{- $services := .Values.platform.services | default dict -}}
{{- $service := required "platform.services.mlflow : valeurs transmises par l'application racine requises" (get $services "mlflow") -}}
{{- $expected := printf "http://%s:%v" .Release.Name .Values.port -}}
{{- if ne ($service.address | default "") $expected -}}
{{- fail (printf "services.mlflow.address : %s attendu (Service du serveur, nommé par la release), trouvé %s" $expected ($service.address | default "rien")) -}}
{{- end -}}
{{- $_ := required "services.mlflow.secretName : secret du compte administrateur requis" $service.secretName -}}
{{- $_ := required "services.mlflow.databaseSecret : secret du rôle PostgreSQL requis" $service.databaseSecret -}}
{{- $postgresql := get $services "postgresql" | default dict -}}
{{- if ne ($postgresql.mode | default "") "managed" -}}
{{- fail "services.mlflow : mode managed seulement avec services.postgresql en managed, qui crée son rôle et ses bases" -}}
{{- end -}}
{{- $_ := required "s3.secretName : secret des clés S3 des services requis" .Values.platform.s3.secretName -}}
{{- toYaml $service -}}
{{- end -}}

{{- /* Étiquettes communes, et sélecteur. */ -}}
{{- define "mlflow.selector" -}}
app.kubernetes.io/name: mlflow
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}
{{- define "mlflow.labels" -}}
{{ include "mlflow.selector" . }}
app.kubernetes.io/part-of: platform
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end -}}
