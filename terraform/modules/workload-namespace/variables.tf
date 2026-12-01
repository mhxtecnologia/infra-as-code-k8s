variable "name" {
  description = "Namespace name."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?$", var.name))
    error_message = "name must be a valid DNS label."
  }
}

variable "labels" {
  description = "Extra labels for the namespace. Pod Security labels always win."
  type        = map(string)
  default     = {}
}

variable "pod_security_version" {
  description = "Pod Security Standards version the namespace is pinned to."
  type        = string
  default     = "v1.34"

  validation {
    condition     = can(regex("^(latest|v1\\.[0-9]+)$", var.pod_security_version))
    error_message = "pod_security_version must be latest or v1.<minor>."
  }
}

variable "quota" {
  description = "Compute quota of the namespace."
  type = object({
    requests_cpu    = string
    requests_memory = string
    limits_cpu      = string
    limits_memory   = string
    pods            = string
    services        = string
  })
  default = {
    requests_cpu    = "2"
    requests_memory = "2Gi"
    limits_cpu      = "4"
    limits_memory   = "4Gi"
    pods            = "20"
    services        = "5"
  }
}
