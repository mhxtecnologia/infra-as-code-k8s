variable "app_namespace" {
  description = "Namespace of the demo application."
  type        = string
  default     = "demo"
}

variable "repo_url" {
  description = "Git repository Argo CD syncs from."
  type        = string
  default     = "https://github.com/mhxtecnologia/infra-as-code-k8s.git"
}

variable "target_revision" {
  description = "Branch, tag or commit SHA Argo CD tracks (CI passes the commit under test)."
  type        = string
  default     = "main"
}

variable "argocd_chart_version" {
  description = "argo-cd chart version (Argo CD 3.6)."
  type        = string
  default     = "10.20.2"
}

variable "argocd_apps_chart_version" {
  description = "argocd-apps chart version."
  type        = string
  default     = "2.0.10"
}

variable "metrics_server_chart_version" {
  description = "metrics-server chart version."
  type        = string
  default     = "3.14.0"
}
