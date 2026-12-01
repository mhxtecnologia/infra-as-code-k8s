# infra-as-code-k8s

[![CI](https://github.com/mhxtecnologia/infra-as-code-k8s/actions/workflows/ci.yml/badge.svg)](https://github.com/mhxtecnologia/infra-as-code-k8s/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Infrastructure as code for a local Kubernetes platform: **Terraform** modules provision a
**kind** cluster, a Pod Security `restricted` namespace, **metrics-server** and **Argo CD**;
from then on, **GitOps** takes over and Argo CD deploys a hardened **Helm chart** straight
from this repository. Every push spins up the whole thing in CI and runs a smoke test that
proves the security controls actually work, not just that the YAML is valid.

## Architecture

```mermaid
flowchart LR
    subgraph tf["Terraform (remote state in PostgreSQL)"]
        S1["stack: cluster<br/>module kind-cluster"]
        S2["stack: platform<br/>modules workload-namespace + argocd<br/>helm_release metrics-server"]
        S1 -- terraform_remote_state --> S2
    end

    subgraph kind["kind cluster (Kubernetes 1.34)"]
        ARGO["Argo CD<br/>root Application"]
        subgraph demo["namespace demo · PodSecurity restricted · quota"]
            DEP["Deployment demo-app"] --- HPA["HPA (CPU)"]
            DEP --- NP["NetworkPolicy<br/>default deny + allow clients"]
            DEP --- PDB["PodDisruptionBudget"]
        end
        MS["metrics-server"] --> HPA
    end

    GIT[("this Git repo<br/>gitops/apps · charts/demo-app")]
    S1 --> kind
    S2 --> ARGO
    GIT -- "app of apps (sync, prune, self-heal)" --> ARGO
    ARGO --> demo
```

| Path | What it is |
|---|---|
| `terraform/modules/kind-cluster` | kind cluster (node image pinned by digest, API on loopback) + `kind_load` of local images |
| `terraform/modules/workload-namespace` | Namespace with Pod Security Admission `restricted` (enforce/audit/warn), ResourceQuota and LimitRange |
| `terraform/modules/argocd` | Argo CD via the official chart + the root Application (app of apps) |
| `terraform/stacks/cluster`, `terraform/stacks/platform` | Root modules, each with its own remote state |
| `gitops/apps` | App-of-apps chart: a least-privilege `AppProject` and the `demo-app` Application |
| `charts/demo-app` | Helm chart: Deployment, Service, HPA, NetworkPolicy, PDB, ServiceAccount, values schema |
| `app/` | Tiny Go HTTP service (probes, graceful shutdown, CPU endpoint for the HPA) |
| `scripts/smoke.sh` | End-to-end checks against the running cluster |

## Technical decisions

- **Two stacks, two states.** The cluster and the platform live in separate root modules.
  Configuring the `kubernetes`/`helm` providers from attributes of a resource created in
  the same apply is a known Terraform anti-pattern (providers are configured before the
  plan knows those values). The platform stack reads the cluster credentials through
  `terraform_remote_state`, so it never depends on whatever kubeconfig the machine has.
- **Remote state in PostgreSQL.** The `pg` backend gives shared remote state with
  locking (PostgreSQL advisory locks), one schema per stack. The connection string comes from
  `PG_CONN_STR`, never from code; the database listens only on `127.0.0.1` and its
  password is generated at random into a git-ignored `.env`.
- **GitOps with app of apps.** Terraform installs Argo CD and exactly one root
  Application; everything else is rendered from `gitops/apps`. The root passes the
  repository URL and revision down, so CI syncs **the commit under test**, and the
  smoke test asserts the synced revision matches it.
- **Least privilege in Argo CD.** The `demo` AppProject only accepts this repository, only
  deploys to the `demo` namespace, allows no cluster-scoped resources and whitelists just
  the six kinds the chart uses. The namespace itself belongs to Terraform
  (`CreateNamespace=false`), so its Pod Security labels and quota cannot be changed from Git.
- **Pod Security `restricted`.** Non-root UID 65532, `seccompProfile: RuntimeDefault`,
  no privilege escalation, all capabilities dropped, read-only root filesystem, no
  service account token, distroless image without a shell.
- **Zero-trust networking.** A default-deny policy (ingress and egress) for the whole
  namespace, plus one policy that lets only pods labeled `demo-app/client=true`, in an
  allow-list of namespaces, reach the HTTP port. Namespaces are matched on
  `kubernetes.io/metadata.name`, which the API server sets and nobody can change, rather
  than on a custom label that any namespace owner could put on their own namespace. The app opens no
  connections, so no egress is allowed at all. kind's default CNI (kindnet) enforces
  NetworkPolicy, and the smoke test checks both the allowed and the blocked paths.
- **Probes that mean something.** `startupProbe` guards slow starts, `livenessProbe` hits a
  dependency-free endpoint (so an outage elsewhere doesn't restart every pod), and
  `readinessProbe` flips to 503 on SIGTERM. A `preStop` sleep gives the endpoints time
  to update before the server drains connections.
- **HPA without fighting GitOps.** When autoscaling is on, `replicas` is omitted from the
  Deployment, so Argo CD and the HPA never overwrite each other. Scale-down has a
  stabilization window to avoid flapping.
- **Pinned everything.** Terraform providers via committed lock files (5 platforms), kind
  node image by digest, chart versions, tool images in CI, and the CRD schema catalog by
  commit.

## Run it

Requirements: Docker, GNU Make, bash, Terraform >= 1.10 and kubectl (Linux, macOS or WSL).

```bash
make up      # state DB → app image → kind cluster → platform → smoke test
```

Then:

```bash
export KUBECONFIG=$PWD/terraform/stacks/cluster/.kubeconfig
kubectl -n argocd port-forward svc/argocd-server 8080:80        # Argo CD UI
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d                    # user: admin
kubectl -n demo port-forward svc/demo-app 9090:80                 # the app
```

By default Argo CD tracks `main` of this repository on GitHub. To deploy your own fork or
branch: `make platform REPO_URL=https://github.com/<you>/infra-as-code-k8s.git TARGET_REVISION=<branch>`.

Other targets: `make plan`, `make lint` (all linters through pinned Docker images),
`make test`, `make reload-image` (after rebuilding the app), `make down` (destroys platform
and cluster; the state volume is kept). `make help` lists them.

## Tests and CI

| Job | What it checks |
|---|---|
| Terraform | `terraform fmt`, `init` + `validate` of every stack and module (lock files read-only), `tflint` with the full Terraform ruleset |
| Plan | `terraform plan` of the cluster stack against the PostgreSQL remote state, published to the job summary |
| Manifests | `helm lint --strict` (with a JSON schema for values), `kubeconform -strict` against Kubernetes 1.34 and the Argo CD CRDs, `checkov` (Terraform, rendered manifests, Dockerfile, GitHub Actions, secrets), `shellcheck` |
| App | `go vet` and `go test -race` for the demo service, image build |
| kind + Argo CD | `make up` on the runner, then `scripts/smoke.sh` |

The smoke test verifies, on a real cluster:

1. Argo CD's root and `demo-app` Applications are `Synced/Healthy` **at the commit under test**.
2. The namespace enforces Pod Security `restricted` and the API server rejects a privileged pod.
3. A labeled client in an allow-listed namespace gets a response; an unlabeled pod in that
   namespace, and a labeled pod in a namespace that forged an "access granted" label, are both
   blocked by NetworkPolicy.
4. The HPA receives metrics from metrics-server and scales the Deployment out under CPU load.
5. Deleting the Service by hand is undone by Argo CD's self-heal.

Checkov exceptions are listed with their reasons in [`.checkov.yaml`](.checkov.yaml): the
image is built locally and loaded into the kind nodes, so there is no registry digest to pin
and `imagePullPolicy: Always` would fail.

## License

[MIT](LICENSE)
