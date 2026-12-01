# Lidas pela stack de plataforma via terraform_remote_state.
output "cluster_name" {
  description = "Name of the kind cluster."
  value       = module.cluster.name
}

output "context_name" {
  description = "kubeconfig context of the cluster."
  value       = module.cluster.context_name
}

output "kubeconfig_path" {
  description = "Kubeconfig written by kind."
  value       = module.cluster.kubeconfig_path
}

output "endpoint" {
  description = "API server URL."
  value       = module.cluster.endpoint
}

output "cluster_ca_certificate" {
  description = "PEM CA certificate of the API server."
  value       = module.cluster.cluster_ca_certificate
}

output "client_certificate" {
  description = "PEM client certificate of the cluster admin."
  value       = module.cluster.client_certificate
  sensitive   = true
}

output "client_key" {
  description = "PEM client key of the cluster admin."
  value       = module.cluster.client_key
  sensitive   = true
}
