output "app_namespace" {
  description = "Namespace of the demo application."
  value       = module.app_namespace.name
}

output "argocd_namespace" {
  description = "Namespace where Argo CD runs."
  value       = module.argocd.namespace
}

output "argocd_version" {
  description = "Argo CD version installed."
  value       = module.argocd.argocd_version
}
