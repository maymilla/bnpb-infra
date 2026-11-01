{{- define "service.labels" -}}
{{ include "service.selectorLabels" . }}
app.kubernetes.io/part-of: bnpb
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
bnpb.io/env: {{ .Values.global.environment | quote }}
{{- end }}

{{- define "service.selectorLabels" -}}
app.kubernetes.io/name: {{ .Release.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "service.image" -}}
{{- $registry := required "global.registry wajib diisi" .Values.global.registry -}}
{{- $tag := required "global.imageTag wajib diisi" .Values.global.imageTag -}}
{{- if eq $tag "latest" }}{{ fail "global.imageTag tidak boleh latest" }}{{ end -}}
{{- $repo := .Values.image.repository | default (printf "bnpb/%s" .Release.Name) -}}
{{ printf "%s/%s:%s" $registry $repo $tag }}
{{- end }}
