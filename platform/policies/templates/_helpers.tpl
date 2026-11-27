{{- define "policies.labels" -}}
app.kubernetes.io/part-of: argo-workflows-platform
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{- define "policies.annotations" -}}
policies.kyverno.io/category: Argo Workflows Multi-Tenancy
policies.kyverno.io/subject: {{ .subject }}
policies.kyverno.io/description: {{ .description | quote }}
{{- end }}

{{/* match block for Argo workflow-like CRs in tenant namespaces */}}
{{- define "policies.matchWorkflowKinds" -}}
any:
  - resources:
      kinds:
        - argoproj.io/v1alpha1/Workflow
        - argoproj.io/v1alpha1/WorkflowTemplate
        - argoproj.io/v1alpha1/CronWorkflow
      namespaceSelector:
        {{- toYaml .Values.tenantNamespaceSelector | nindent 8 }}
{{- end }}
