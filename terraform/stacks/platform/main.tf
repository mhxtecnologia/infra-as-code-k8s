# Camada 2: a plataforma sobre o cluster — namespace da aplicação com
# PodSecurity "restricted", metrics-server (fonte de métricas do HPA) e Argo CD,
# que assume a entrega das aplicações a partir do Git.
data "terraform_remote_state" "cluster" {
  backend = "pg"
  config = {
    schema_name = "cluster"
  }
}

locals {
  cluster = data.terraform_remote_state.cluster.outputs
}

module "app_namespace" {
  source = "../../modules/workload-namespace"

  name = var.app_namespace
  labels = {
    "app.kubernetes.io/part-of" = "infra-as-code-k8s"
  }
}

resource "helm_release" "metrics_server" {
  name       = "metrics-server"
  repository = "https://kubernetes-sigs.github.io/metrics-server/"
  chart      = "metrics-server"
  version    = var.metrics_server_chart_version
  namespace  = "kube-system"
  wait       = true

  values = [yamlencode({
    # O kubelet do kind usa certificado autoassinado. Aceitável só no cluster
    # local; num cluster real o kubelet tem certificado assinado pela CA.
    args = ["--kubelet-insecure-tls"]
  })]
}

module "argocd" {
  source = "../../modules/argocd"

  argocd_chart_version      = var.argocd_chart_version
  argocd_apps_chart_version = var.argocd_apps_chart_version
  repo_url                  = var.repo_url
  target_revision           = var.target_revision

  # O namespace da aplicação precisa existir antes do primeiro sync: o
  # AppProject não deixa o Argo CD criar namespaces.
  depends_on = [module.app_namespace, helm_release.metrics_server]
}
