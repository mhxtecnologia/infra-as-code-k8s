# Argo CD instalado pelo chart oficial e uma Application raiz ("app of apps")
# que aponta para gitops/apps neste repositório. A partir dela, o estado das
# aplicações vem do Git, não do Terraform.
resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = var.argocd_chart_version
  namespace        = var.namespace
  create_namespace = true
  wait             = true
  timeout          = 600

  values = [yamlencode({
    # Componentes que a demonstração não usa ficam desligados: menos superfície
    # de ataque e menos memória no cluster local.
    dex           = { enabled = false }
    notifications = { enabled = false }
    applicationSet = {
      enabled = false
    }
    configs = {
      cm = {
        "admin.enabled"          = true
        "timeout.reconciliation" = "60s"
      }
      params = {
        # A UI só é alcançada por kubectl port-forward (sem Ingress).
        "server.insecure" = true
      }
    }
  })]
}

resource "helm_release" "root_app" {
  name       = "argocd-root"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argocd-apps"
  version    = var.argocd_apps_chart_version
  namespace  = var.namespace
  wait       = true

  values = [yamlencode({
    applications = {
      root = {
        # Sem o finalizer de cascata: o destroy do Terraform não fica preso
        # esperando o Argo CD apagar recursos que o próprio destroy remove.
        namespace = var.namespace
        project   = "default"
        source = {
          repoURL        = var.repo_url
          targetRevision = var.target_revision
          path           = var.apps_path
          helm = {
            valuesObject = {
              repoURL  = var.repo_url
              revision = var.target_revision
            }
          }
        }
        destination = {
          server    = "https://kubernetes.default.svc"
          namespace = var.namespace
        }
        syncPolicy = {
          automated = {
            prune    = true
            selfHeal = true
          }
          retry = {
            limit = 5
            backoff = {
              duration    = "10s"
              factor      = 2
              maxDuration = "3m"
            }
          }
        }
      }
    }
  })]

  depends_on = [helm_release.argocd]
}
