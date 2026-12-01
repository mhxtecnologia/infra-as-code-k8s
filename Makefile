# Ponto de entrada do projeto: "make up" sobe tudo do zero (estado remoto,
# imagem, cluster, plataforma) e roda o smoke test. Requer bash, Docker,
# Terraform >= 1.10 e kubectl.
SHELL := bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := help

# O .env é gerado na primeira execução, com senha aleatória para o banco do
# estado; o make relê o arquivo logo depois de criá-lo.
-include .env
export TF_STATE_DB_PASSWORD

TF ?= terraform
CLUSTER_STACK := terraform/stacks/cluster
PLATFORM_STACK := terraform/stacks/platform
APP_VERSION := 0.1.0
APP_IMAGE := demo-app:$(APP_VERSION)
REPO_URL ?= https://github.com/mhxtecnologia/infra-as-code-k8s.git
TARGET_REVISION ?= main
EXPECTED_REVISION ?=

export PG_CONN_STR := postgres://terraform:$(TF_STATE_DB_PASSWORD)@127.0.0.1:55432/tfstate?sslmode=disable
export KUBECONFIG := $(CURDIR)/$(CLUSTER_STACK)/.kubeconfig

# Imagens fixadas das ferramentas de lint: ninguém precisa instalá-las.
TFLINT_IMAGE := ghcr.io/terraform-linters/tflint:v0.66.0
HELM_IMAGE := alpine/helm:3.22.1
KUBECONFORM_IMAGE := ghcr.io/yannh/kubeconform:v0.8.0
CHECKOV_IMAGE := bridgecrew/checkov:3.4.14
K8S_VERSION := 1.34.11
CRD_SCHEMAS := https://raw.githubusercontent.com/datreeio/CRDs-catalog/b50f3fbc45169a14b6d2d3f767b32fd96ef4a3fa/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json
DOCKER_RUN := docker run --rm -v "$(CURDIR):/work" -w /work

.PHONY: help up down state image reload-image cluster platform smoke plan lint render test

help: ## Lista os alvos
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-14s %s\n", $$1, $$2}'

.env:
	@umask 077; echo "TF_STATE_DB_PASSWORD=$$(openssl rand -hex 24)" > .env
	@echo "created .env with a random state database password"

up: state image cluster platform smoke ## Sobe tudo e roda o smoke test

state: .env ## Sobe o PostgreSQL do estado remoto
	docker compose up --detach --wait tfstate-db

image: ## Constrói a imagem da aplicação
	docker build --build-arg VERSION=$(APP_VERSION) --tag $(APP_IMAGE) app

cluster: state ## Cria o cluster kind e carrega a imagem nos nós
	$(TF) -chdir=$(CLUSTER_STACK) init -input=false
	$(TF) -chdir=$(CLUSTER_STACK) apply -input=false -auto-approve \
	  -var='preload_images=["$(APP_IMAGE)"]'

reload-image: image ## Recarrega a imagem nos nós após um rebuild
	$(TF) -chdir=$(CLUSTER_STACK) apply -input=false -auto-approve \
	  -var='preload_images=["$(APP_IMAGE)"]' \
	  -replace='module.cluster.kind_load.images["$(APP_IMAGE)"]'

platform: state ## Instala namespace, metrics-server e Argo CD
	$(TF) -chdir=$(PLATFORM_STACK) init -input=false
	$(TF) -chdir=$(PLATFORM_STACK) apply -input=false -auto-approve \
	  -var='repo_url=$(REPO_URL)' -var='target_revision=$(TARGET_REVISION)'

smoke: ## Roda o smoke test contra o cluster
	EXPECTED_REVISION='$(EXPECTED_REVISION)' bash scripts/smoke.sh

plan: state ## Mostra o plano da stack do cluster
	$(TF) -chdir=$(CLUSTER_STACK) init -input=false
	$(TF) -chdir=$(CLUSTER_STACK) plan -input=false -var='preload_images=["$(APP_IMAGE)"]'

down: state ## Destrói plataforma e cluster (o volume do estado é mantido)
	$(TF) -chdir=$(PLATFORM_STACK) destroy -input=false -auto-approve
	$(TF) -chdir=$(CLUSTER_STACK) destroy -input=false -auto-approve \
	  -var='preload_images=["$(APP_IMAGE)"]'
	docker compose stop

test: ## Testes da aplicação
	cd app && go test -race -count=1 ./...

render: ## Renderiza os charts em rendered/ para lint e checkov
	rm -rf rendered && mkdir -p rendered
	$(DOCKER_RUN) $(HELM_IMAGE) template demo-app charts/demo-app --namespace demo > rendered/demo-app.yaml
	$(DOCKER_RUN) $(HELM_IMAGE) template root gitops/apps --namespace argocd > rendered/gitops-apps.yaml

lint: render ## fmt, tflint, helm lint, kubeconform e checkov (via Docker)
	$(TF) fmt -check -recursive terraform
	$(DOCKER_RUN) --entrypoint sh $(TFLINT_IMAGE) -c 'tflint --init && tflint --recursive --config "$$PWD/.tflint.hcl"'
	$(DOCKER_RUN) $(HELM_IMAGE) lint --strict charts/demo-app
	$(DOCKER_RUN) $(HELM_IMAGE) lint --strict gitops/apps
	$(DOCKER_RUN) $(KUBECONFORM_IMAGE) -strict -summary -kubernetes-version $(K8S_VERSION) \
	  -schema-location default -schema-location '$(CRD_SCHEMAS)' rendered/
	$(DOCKER_RUN) $(CHECKOV_IMAGE) --config-file .checkov.yaml
