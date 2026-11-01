{{- define "service.labels" -}}
{{ include "service.selectorLabels" . }}
app.kubernetes.io/part-of: bnpb
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
bnpb.io/env: {{ .Values.global.environment | quote }}
{{- end }}

{{- define "service.podLabels" -}}
{{ include "service.selectorLabels" . }}
app.kubernetes.io/part-of: bnpb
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

{{- define "service.dnsEgress" -}}
- to:
    - namespaceSelector:
        matchLabels:
          kubernetes.io/metadata.name: kube-system
      podSelector:
        matchLabels:
          k8s-app: kube-dns
  ports:
    - port: 53
      protocol: UDP
    - port: 53
      protocol: TCP
{{- end }}
