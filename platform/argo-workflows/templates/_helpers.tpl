{{- define "platform.labels" -}}
app.kubernetes.io/part-of: argo-workflows-platform
app.kubernetes.io/managed-by: {{ .Release.Service }}
platform.example.com/environment: {{ .Values.platform.environment }}
{{- end }}

{{/*
Build an Argo SSO rbac-rule expression from a list of Entra group object IDs:
  ["a","b"] -> "'a' in groups || 'b' in groups"
*/}}
{{- define "platform.groupsRule" -}}
{{- $parts := list -}}
{{- range . }}{{- $parts = append $parts (printf "'%s' in groups" .) -}}{{- end -}}
{{- join " || " $parts -}}
{{- end }}
