variable "cluster_name" {
  description = "Name of the kind cluster."
  type        = string
  default     = "iac-demo"
}

variable "node_image" {
  description = "kindest/node image (Kubernetes 1.34) pinned by digest."
  type        = string
  default     = "kindest/node:v1.34.11@sha256:44e222ee2132dab25ff87301682f89eb82c7880ea3a1bf543bfe9708fd08d67d"
}

variable "worker_count" {
  description = "Number of worker nodes."
  type        = number
  default     = 1
}

variable "preload_images" {
  description = "Local images loaded into the nodes (e.g. the demo app)."
  type        = set(string)
  default     = []
}

variable "kubeconfig_path" {
  description = "Kubeconfig output path. Defaults to .kubeconfig next to this stack (git-ignored)."
  type        = string
  default     = null
}
