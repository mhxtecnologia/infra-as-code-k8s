# Camada 1: o cluster. Fica num estado separado da camada de plataforma para
# os providers kubernetes/helm nunca serem configurados com valores que só
# existem depois do apply deste mesmo estado.
locals {
  kubeconfig_path = coalesce(var.kubeconfig_path, abspath("${path.root}/.kubeconfig"))
}

module "cluster" {
  source = "../../modules/kind-cluster"

  name            = var.cluster_name
  node_image      = var.node_image
  worker_count    = var.worker_count
  preload_images  = var.preload_images
  kubeconfig_path = local.kubeconfig_path
}
