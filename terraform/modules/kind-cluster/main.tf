# Cluster Kubernetes local com kind: um control-plane e N workers, imagem do
# nó fixada por digest para o cluster ser reprodutível.
resource "kind_cluster" "this" {
  name            = var.name
  node_image      = var.node_image
  kubeconfig_path = var.kubeconfig_path
  wait_for_ready  = true

  kind_config {
    kind        = "Cluster"
    api_version = "kind.x-k8s.io/v1alpha4"

    # A API do cluster só escuta no loopback da máquina.
    networking {
      api_server_address = "127.0.0.1"
    }

    node {
      role = "control-plane"
    }

    dynamic "node" {
      for_each = range(var.worker_count)
      content {
        role = "worker"
      }
    }
  }
}

# Imagens construídas localmente e copiadas para os nós, dispensando um
# registry: equivale ao "kind load docker-image".
resource "kind_load" "images" {
  for_each = var.preload_images

  cluster_name = kind_cluster.this.name
  image        = each.value
}
