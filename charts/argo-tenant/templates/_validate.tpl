{{- /* Platform guard-rails evaluated at render time: a bad tenant PR fails in CI and in Argo CD. */ -}}
{{- define "tenant.validate" -}}
{{- $v := .Values -}}
{{- if not $v.tenant.name }}{{ fail "tenant.name is required (injected by the ApplicationSet)" }}{{ end -}}
{{- if not (regexMatch "^[0-9]+$" (toString $v.quota.requestsCpu)) }}{{ fail "quota.requestsCpu must be whole cores, e.g. \"8\"" }}{{ end -}}
{{- if gt (atoi (toString $v.quota.requestsCpu)) (int $v.platformDefaults.maxQuota.requestsCpu) }}{{ fail (printf "quota.requestsCpu exceeds platform maximum %v - raise a capacity request" $v.platformDefaults.maxQuota.requestsCpu) }}{{ end -}}
{{- if not (regexMatch "^[0-9]+Gi$" $v.quota.requestsMemory) }}{{ fail "quota.requestsMemory must be expressed in Gi, e.g. 32Gi" }}{{ end -}}
{{- if gt (atoi (trimSuffix "Gi" $v.quota.requestsMemory)) (int $v.platformDefaults.maxQuota.requestsMemoryGi) }}{{ fail "quota.requestsMemory exceeds platform maximum - raise a capacity request" }}{{ end -}}
{{- if gt (atoi (toString $v.quota.pods)) (int $v.platformDefaults.maxQuota.pods) }}{{ fail "quota.pods exceeds platform maximum" }}{{ end -}}
{{- if gt (int $v.parallelismLimit) (int $v.platformDefaults.maxParallelism) }}{{ fail "parallelismLimit exceeds platform maximum" }}{{ end -}}
{{- if and $v.workloadIdentity.enabled (not $v.workloadIdentity.clientId) }}{{ fail "workloadIdentity.clientId is required when workloadIdentity.enabled=true" }}{{ end -}}
{{- if and $v.artifactRepository.enabled (not (or $v.artifactRepository.storageAccount $v.artifactRepository.endpoint)) }}{{ fail "artifactRepository.storageAccount (or endpoint) is required when artifactRepository.enabled=true" }}{{ end -}}
{{- if and $v.secretStore.enabled (not $v.secretStore.vaultUrl) }}{{ fail "secretStore.vaultUrl is required when secretStore.enabled=true" }}{{ end -}}
{{- if $v.gitops.enabled }}
  {{- $ok := false -}}
  {{- range $v.platformDefaults.allowedRepoPrefixes }}{{- if hasPrefix . $v.gitops.repoURL }}{{- $ok = true -}}{{- end -}}{{- end -}}
  {{- if not $ok }}{{ fail (printf "gitops.repoURL %q is not under an allowed prefix %v" $v.gitops.repoURL $v.platformDefaults.allowedRepoPrefixes) }}{{ end -}}
{{- end -}}
{{- end }}
