output "name" {
  description = "Cluster name."
  value       = kind_cluster.this.name
}

output "context_name" {
  description = "kubeconfig context of the cluster."
  value       = kind_cluster.this.context_name
}

output "kubeconfig_path" {
  description = "Path of the kubeconfig file written by kind."
  value       = kind_cluster.this.kubeconfig_path
}

output "endpoint" {
  description = "API server URL."
  value       = kind_cluster.this.endpoint
}

output "cluster_ca_certificate" {
  description = "PEM CA certificate of the API server."
  value       = kind_cluster.this.cluster_ca_certificate
}

output "client_certificate" {
  description = "PEM client certificate of the cluster admin."
  value       = kind_cluster.this.client_certificate
  sensitive   = true
}

output "client_key" {
  description = "PEM client key of the cluster admin."
  value       = kind_cluster.this.client_key
  sensitive   = true
}
