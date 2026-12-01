variable "namespace" {
  description = "Namespace where Argo CD runs."
  type        = string
  default     = "argocd"
}

variable "argocd_chart_version" {
  description = "Version of the argo-cd Helm chart."
  type        = string
}

variable "argocd_apps_chart_version" {
  description = "Version of the argocd-apps Helm chart."
  type        = string
}

variable "repo_url" {
  description = "Git repository Argo CD syncs from."
  type        = string

  validation {
    condition     = startswith(var.repo_url, "https://")
    error_message = "repo_url must use https."
  }
}

variable "target_revision" {
  description = "Branch, tag or commit SHA Argo CD tracks."
  type        = string
  default     = "main"
}

variable "apps_path" {
  description = "Path, inside the repository, of the app-of-apps chart."
  type        = string
  default     = "gitops/apps"
}
