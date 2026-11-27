{{- define "gitops.syncPolicy" -}}
{{- toYaml .Values.syncPolicy }}
{{- end }}

{{- define "gitops.labels" -}}
app.kubernetes.io/part-of: argo-workflows-platform
platform.example.com/environment: {{ .Values.environment }}
{{- end }}
