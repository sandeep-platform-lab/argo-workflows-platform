{{- define "tenant.namespace" -}}
{{- printf "%s%s" .Values.global.namespacePrefix .Values.tenant.name -}}
{{- end }}

{{- define "tenant.labels" -}}
app.kubernetes.io/part-of: argo-workflows-platform
app.kubernetes.io/managed-by: {{ .Release.Service }}
platform.example.com/tenant: {{ .Values.tenant.name }}
platform.example.com/environment: {{ .Values.global.environment }}
{{- end }}

{{/* ["a","b"] -> "'a' in groups || 'b' in groups" */}}
{{- define "tenant.groupsRule" -}}
{{- $parts := list -}}
{{- range . }}{{- $parts = append $parts (printf "'%s' in groups" .) -}}{{- end -}}
{{- join " || " $parts -}}
{{- end }}

{{/* All workflow service accounts: wf-executor + extras */}}
{{- define "tenant.workflowServiceAccounts" -}}
{{- $list := list (dict "name" "wf-executor" "clientId" .Values.workloadIdentity.clientId) -}}
{{- range .Values.extraWorkflowServiceAccounts }}{{- $list = append $list . -}}{{- end -}}
{{- toJson $list -}}
{{- end }}
