variable "name" {
  description = "Cluster name (also used as the kubeconfig context suffix)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9]{0,30}[a-z0-9])?$", var.name))
    error_message = "name must be a DNS label of at most 32 characters."
  }
}

variable "node_image" {
  description = "kindest/node image pinned by digest."
  type        = string

  validation {
    condition     = can(regex("^kindest/node:v[0-9.]+@sha256:[a-f0-9]{64}$", var.node_image))
    error_message = "node_image must be kindest/node:<version>@sha256:<digest>."
  }
}

variable "worker_count" {
  description = "Number of worker nodes besides the control plane."
  type        = number
  default     = 1

  validation {
    condition     = var.worker_count >= 0 && var.worker_count <= 3 && floor(var.worker_count) == var.worker_count
    error_message = "worker_count must be an integer between 0 and 3."
  }
}

variable "preload_images" {
  description = "Local Docker images (name:tag) copied into every node."
  type        = set(string)
  default     = []

  validation {
    condition     = alltrue([for image in var.preload_images : can(regex(":[A-Za-z0-9_.-]+$", image)) && !endswith(image, ":latest")])
    error_message = "preload_images entries need an explicit tag other than latest."
  }
}

variable "kubeconfig_path" {
  description = "Where the kubeconfig of the cluster is written."
  type        = string
}
