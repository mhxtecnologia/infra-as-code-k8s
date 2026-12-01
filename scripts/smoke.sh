#!/usr/bin/env bash
# Smoke test do cluster provisionado: confere o GitOps (Argo CD sincronizado na
# revisão esperada), PodSecurity "restricted", NetworkPolicy, HPA escalando sob
# carga e o self-heal do Argo CD. Usa o kubeconfig apontado por KUBECONFIG.
set -euo pipefail

APP_NS="${APP_NAMESPACE:-demo}"
ARGO_NS="${ARGOCD_NAMESPACE:-argocd}"
EXPECTED_REVISION="${EXPECTED_REVISION:-}"
CURL_IMAGE="curlimages/curl:8.23.0"
# Precisa constar em networkPolicy.clientNamespaces do chart.
CLIENTS_NS="demo-clients"
OUTSIDER_NS="smoke-outsider"
APP_URL="http://demo-app.${APP_NS}.svc.cluster.local"

log() { printf '\n==> %s\n' "$*"; }
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

cleanup() {
  kubectl delete namespace "$CLIENTS_NS" "$OUTSIDER_NS" --ignore-not-found --wait=false >/dev/null 2>&1 || true
}
trap cleanup EXIT

# Espera até o comando ($2...) imprimir exatamente o valor $1.
wait_for_value() {
  local want="$1" timeout="$2"; shift 2
  local deadline=$((SECONDS + timeout)) got=""
  while ((SECONDS < deadline)); do
    got="$("$@" 2>/dev/null || true)"
    [[ "$got" == "$want" ]] && return 0
    sleep 5
  done
  printf 'last value: %q (wanted %q)\n' "$got" "$want" >&2
  return 1
}

app_status() {
  kubectl -n "$ARGO_NS" get application "$1" \
    -o jsonpath='{.status.sync.status}/{.status.health.status}'
}

# Namespace de teste já no perfil "restricted", como o da aplicação. O rótulo
# extra simula alguém tentando se autorizar rotulando o próprio namespace.
create_namespace() {
  local name="$1" extra_label="$2"
  kubectl apply -f - >/dev/null <<EOF
apiVersion: v1
kind: Namespace
metadata:
  name: ${name}
  labels:
    pod-security.kubernetes.io/enforce: restricted
    ${extra_label}
EOF
}

# Pod cliente que roda um script sh com a imagem do curl, compatível com o
# perfil "restricted".
client_pod() {
  local name="$1" namespace="$2" client_label="$3" script="$4"
  # Indenta o script para o bloco literal do YAML.
  local indented="          ${script//$'\n'/$'\n'          }"
  kubectl apply -f - >/dev/null <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: ${name}
  namespace: ${namespace}
  labels:
    demo-app/client: "${client_label}"
spec:
  restartPolicy: Never
  automountServiceAccountToken: false
  securityContext:
    runAsNonRoot: true
    runAsUser: 100
    runAsGroup: 101
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: curl
      image: ${CURL_IMAGE}
      command: ["sh", "-c"]
      args:
        - |
${indented}
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop: ["ALL"]
      resources:
        requests: { cpu: 10m, memory: 16Mi }
        limits: { cpu: 200m, memory: 32Mi }
EOF
}

pod_phase() { kubectl -n "$1" get pod "$2" -o jsonpath='{.status.phase}'; }

log "Argo CD: root and demo-app applications Synced/Healthy"
wait_for_value "Synced/Healthy" 600 app_status root || fail "root application not healthy"
wait_for_value "Synced/Healthy" 600 app_status demo-app || {
  kubectl -n "$ARGO_NS" get application demo-app -o yaml || true
  fail "demo-app application not healthy"
}
revision="$(kubectl -n "$ARGO_NS" get application demo-app -o jsonpath='{.status.sync.revision}')"
echo "synced revision: $revision"
if [[ -n "$EXPECTED_REVISION" && "$revision" != "$EXPECTED_REVISION" ]]; then
  fail "Argo CD synced $revision, expected $EXPECTED_REVISION"
fi
kubectl -n "$APP_NS" rollout status deployment/demo-app --timeout=180s

log "PodSecurity: namespace enforces restricted and rejects a privileged pod"
level="$(kubectl get namespace "$APP_NS" -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}')"
[[ "$level" == "restricted" ]] || fail "namespace $APP_NS enforce label is '$level'"
if out="$(kubectl apply --dry-run=server -f - 2>&1 <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: privileged-probe
  namespace: ${APP_NS}
spec:
  containers:
    - name: probe
      image: ${CURL_IMAGE}
      securityContext:
        privileged: true
EOF
)"; then
  fail "privileged pod was admitted: $out"
fi
grep -q "violates PodSecurity" <<<"$out" || fail "unexpected rejection: $out"
echo "privileged pod rejected by Pod Security Admission"

log "NetworkPolicy: only labeled clients in allow-listed namespaces reach the app"
create_namespace "$CLIENTS_NS" "app.kubernetes.io/part-of: smoke"
# Rótulo forjado: não pode dar acesso, porque a política olha o nome.
create_namespace "$OUTSIDER_NS" "demo-app/access: granted"
# Cliente autorizado: precisa receber a resposta JSON do serviço.
client_pod allowed "$CLIENTS_NS" "true" "curl -fsS --max-time 5 ${APP_URL}/"
# Bloqueados: o teste só passa se a conexão não for estabelecida (exit 28 =
# timeout, 7 = recusada); qualquer outro erro (ex.: DNS) reprova.
blocked_script="curl -sS -o /dev/null --max-time 5 ${APP_URL}/; code=\$?; echo \"curl exit \$code\"; [ \$code -eq 28 ] || [ \$code -eq 7 ]"
client_pod unlabeled "$CLIENTS_NS" "false" "$blocked_script"
client_pod outsider "$OUTSIDER_NS" "true" "$blocked_script"

wait_for_value Succeeded 120 pod_phase "$CLIENTS_NS" allowed || { kubectl -n "$CLIENTS_NS" logs allowed || true; fail "allowed client could not reach the app"; }
kubectl -n "$CLIENTS_NS" logs allowed | grep -q '"service":"demo-app"' || fail "unexpected response from the app"
wait_for_value Succeeded 120 pod_phase "$CLIENTS_NS" unlabeled || { kubectl -n "$CLIENTS_NS" logs unlabeled || true; fail "unlabeled pod was not blocked"; }
wait_for_value Succeeded 120 pod_phase "$OUTSIDER_NS" outsider || { kubectl -n "$OUTSIDER_NS" logs outsider || true; fail "pod from a namespace outside the allow-list was not blocked"; }
echo "allowed client reached the app; unlabeled pod and self-labeled outsider namespace were blocked"

log "HPA: metrics available and the deployment scales out under CPU load"
wait_for_value True 240 kubectl -n "$APP_NS" get hpa demo-app \
  -o jsonpath='{.status.conditions[?(@.type=="ScalingActive")].status}' || {
  kubectl -n "$APP_NS" describe hpa demo-app || true
  fail "HPA never received metrics"
}
min_replicas="$(kubectl -n "$APP_NS" get hpa demo-app -o jsonpath='{.spec.minReplicas}')"
load_script="end=\$((\$(date +%s) + 240)); while [ \$(date +%s) -lt \$end ]; do curl -s -o /dev/null --max-time 5 '${APP_URL}/work?ms=400'; done"
for i in 1 2 3; do
  client_pod "load-$i" "$CLIENTS_NS" "true" "$load_script"
done
deadline=$((SECONDS + 240))
replicas="$min_replicas"
while ((SECONDS < deadline)); do
  replicas="$(kubectl -n "$APP_NS" get hpa demo-app -o jsonpath='{.status.desiredReplicas}')"
  ((replicas > min_replicas)) && break
  sleep 10
done
((replicas > min_replicas)) || { kubectl -n "$APP_NS" describe hpa demo-app || true; fail "HPA did not scale out (desired=$replicas)"; }
echo "HPA scaled demo-app from $min_replicas to $replicas replicas"
kubectl -n "$CLIENTS_NS" delete pod load-1 load-2 load-3 --wait=false >/dev/null

log "Argo CD self-heal: a deleted Service comes back from Git"
uid_before="$(kubectl -n "$APP_NS" get service demo-app -o jsonpath='{.metadata.uid}')"
kubectl -n "$APP_NS" delete service demo-app
deadline=$((SECONDS + 180))
uid_after=""
while ((SECONDS < deadline)); do
  uid_after="$(kubectl -n "$APP_NS" get service demo-app -o jsonpath='{.metadata.uid}' 2>/dev/null || true)"
  [[ -n "$uid_after" && "$uid_after" != "$uid_before" ]] && break
  sleep 5
done
[[ -n "$uid_after" && "$uid_after" != "$uid_before" ]] || fail "Argo CD did not recreate the Service"
echo "Service recreated by Argo CD"

log "All smoke checks passed"
