# Namespace de aplicação com Pod Security Admission no nível "restricted" e
# limites de consumo (ResourceQuota + LimitRange).
locals {
  pod_security_labels = {
    "pod-security.kubernetes.io/enforce"         = "restricted"
    "pod-security.kubernetes.io/enforce-version" = var.pod_security_version
    "pod-security.kubernetes.io/audit"           = "restricted"
    "pod-security.kubernetes.io/audit-version"   = var.pod_security_version
    "pod-security.kubernetes.io/warn"            = "restricted"
    "pod-security.kubernetes.io/warn-version"    = var.pod_security_version
  }
}

resource "kubernetes_namespace_v1" "this" {
  metadata {
    name = var.name
    # Os rótulos de PodSecurity vêm por último para nenhum rótulo extra
    # conseguir afrouxar a política.
    labels = merge(var.labels, local.pod_security_labels)
  }
}

resource "kubernetes_resource_quota_v1" "this" {
  metadata {
    name      = "compute"
    namespace = kubernetes_namespace_v1.this.metadata[0].name
  }

  spec {
    hard = {
      "requests.cpu"    = var.quota.requests_cpu
      "requests.memory" = var.quota.requests_memory
      "limits.cpu"      = var.quota.limits_cpu
      "limits.memory"   = var.quota.limits_memory
      "pods"            = var.quota.pods
      "services"        = var.quota.services
    }
  }
}

# Contêiner sem resources declarados recebe estes valores, em vez de ser
# recusado pela quota.
resource "kubernetes_limit_range_v1" "this" {
  metadata {
    name      = "container-defaults"
    namespace = kubernetes_namespace_v1.this.metadata[0].name
  }

  spec {
    limit {
      type = "Container"
      default_request = {
        cpu    = "50m"
        memory = "64Mi"
      }
      default = {
        cpu    = "250m"
        memory = "128Mi"
      }
    }
  }
}
