output "namespace" {
  description = "Namespace where Argo CD runs."
  value       = helm_release.argocd.namespace
}

output "argocd_version" {
  description = "Argo CD version installed by the chart."
  value       = helm_release.argocd.metadata.app_version
}
