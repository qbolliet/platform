{{- /*
Nom complet des ressources du sous-chart argo-helm, d'après sa propre règle : le nom de la
release s'il contient celui du chart, sinon `<release>-argo-workflows`. Sert à désigner la
ConfigMap du contrôleur depuis l'interface web.
*/ -}}
{{- define "argo-workflows-platform.controllerFullname" -}}
{{- if contains "argo-workflows" .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-argo-workflows" .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{- define "argo-workflows-platform.serverName" -}}
{{- printf "%s-server" (include "argo-workflows-platform.controllerFullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "argo-workflows-platform.serverSelector" -}}
app.kubernetes.io/name: argo-workflows-server
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "argo-workflows-platform.serverLabels" -}}
{{ include "argo-workflows-platform.serverSelector" . }}
app.kubernetes.io/component: server
app.kubernetes.io/version: {{ .Values.ui.image.tag | quote }}
app.kubernetes.io/part-of: platform
{{- end -}}
