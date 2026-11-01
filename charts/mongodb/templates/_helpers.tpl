{{- define "mongodb.labels" -}}
{{ include "mongodb.selectorLabels" . }}
app.kubernetes.io/part-of: bnpb
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
bnpb.io/env: {{ .Values.global.environment | quote }}
{{- end }}

{{- define "mongodb.podLabels" -}}
{{ include "mongodb.selectorLabels" . }}
app.kubernetes.io/part-of: bnpb
bnpb.io/env: {{ .Values.global.environment | quote }}
{{- end }}

{{- define "mongodb.selectorLabels" -}}
app.kubernetes.io/name: {{ .Release.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "mongodb.image" -}}
{{- $registry := required "global.registry wajib diisi" .Values.global.registry -}}
{{ printf "%s/%s:%s" $registry .Values.image.repository .Values.image.tag }}
{{- end }}

{{- define "mongodb.podSecurityContext" -}}
runAsNonRoot: true
runAsUser: 999
runAsGroup: 999
fsGroup: 999
seccompProfile:
  type: RuntimeDefault
{{- end }}

{{- define "mongodb.containerSecurityContext" -}}
runAsNonRoot: true
readOnlyRootFilesystem: true
allowPrivilegeEscalation: false
capabilities:
  drop: [ALL]
seccompProfile:
  type: RuntimeDefault
{{- end }}

{{- define "mongodb.secretEnv" -}}
{{- range . }}
- name: {{ . }}
  valueFrom:
    secretKeyRef:
      name: bnpb-secrets
      key: {{ . }}
{{- end }}
{{- end }}

{{- define "mongodb.secretVolume" -}}
- name: secrets
  csi:
    driver: secrets-store.csi.k8s.io
    readOnly: true
    volumeAttributes:
      secretProviderClass: {{ .Values.global.secretProviderClass }}
{{- end }}

{{- define "mongodb.dnsEgress" -}}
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
