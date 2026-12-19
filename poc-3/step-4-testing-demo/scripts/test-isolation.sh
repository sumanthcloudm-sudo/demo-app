#!/usr/bin/env bash
set -Eeuo pipefail
CONTEXT='kind-accidion-poc3'
POC3_KUBECONFIG="${HOME:?HOME must be set by Git Bash}/.kube/accidion-poc3"
export KUBECONFIG="$POC3_KUBECONFIG"
BASE='http://vault-service.vault-cell.svc.cluster.local/'
fail() { echo "FAIL: $*" >&2; exit 1; }
for tool in kubectl kind; do command -v "$tool" >/dev/null 2>&1 || fail "missing required command $tool"; done
[[ -f "$POC3_KUBECONFIG" ]] || fail "dedicated POC 3 kubeconfig '$POC3_KUBECONFIG' does not exist; refusing to use the default kubeconfig"
KUBECTL_BIN="$(command -v kubectl)"
kubectl() { "$KUBECTL_BIN" --kubeconfig "$POC3_KUBECONFIG" "$@"; }
actual="$(kubectl config current-context)" || fail "cannot read context from dedicated kubeconfig '$POC3_KUBECONFIG'"
[[ "$actual" == "$CONTEXT" ]] || fail "dedicated kubeconfig context is '$actual'; expected $CONTEXT"
kind get clusters | grep -Fx "${CONTEXT#kind-}" >/dev/null || fail "kind cluster not found"
for ns in cell-01 vault-cell; do
  [[ "$(kubectl get namespace "$ns" -o jsonpath='{.metadata.labels.poc}')" == accidion-poc3 ]] || fail "$ns is not labeled as a POC 3 namespace"
done
for item in 'cell-01/gateway-service' 'cell-01/rogue-service' 'vault-cell/vault-service'; do
  ns="${item%%/*}"; name="${item#*/}"
  kubectl -n "$ns" rollout status "deployment/$name" --timeout=180s >/dev/null || fail "$item is not ready"
  ready="$(kubectl -n "$ns" get deploy "$name" -o jsonpath='{.status.readyReplicas}')"
  [[ "$ready" == 1 ]] || fail "$item has no ready replica"
  pod="$(kubectl -n "$ns" get pod -l "app=$name" -o jsonpath='{.items[0].metadata.name}')"
  containers="$(kubectl -n "$ns" get pod "$pod" -o jsonpath='{.spec.containers[*].name} {.spec.initContainers[*].name}')"
  [[ "$containers" == *istio-proxy* ]] || fail "$item does not have an injected Istio sidecar (containers: $containers)"
  app_container="$(kubectl -n "$ns" get pod "$pod" -o jsonpath='{.spec.containers[0].name}')"
  app_ready="$(kubectl -n "$ns" get pod "$pod" -o "jsonpath={.status.containerStatuses[?(@.name==\"$app_container\")].ready}")"
  proxy_ready="$(kubectl -n "$ns" get pod "$pod" -o 'jsonpath={.status.containerStatuses[?(@.name=="istio-proxy")].ready}{.status.initContainerStatuses[?(@.name=="istio-proxy")].ready}')"
  [[ "$app_ready" == true && "$proxy_ready" == true ]] || fail "$item does not have a ready app and Istio sidecar (app=$app_ready proxy=$proxy_ready)"
done
[[ "$(kubectl -n cell-01 get deployment gateway-service -o jsonpath='{.spec.template.spec.serviceAccountName}')" == gateway-service ]] || fail "gateway deployment uses the wrong ServiceAccount"
[[ "$(kubectl -n cell-01 get deployment rogue-service -o jsonpath='{.spec.template.spec.serviceAccountName}')" == rogue-service ]] || fail "rogue deployment uses the wrong ServiceAccount"
mode="$(kubectl -n vault-cell get peerauthentication vault-strict-mtls -o jsonpath='{.spec.mtls.mode}')"
[[ "$mode" == STRICT ]] || fail "vault PeerAuthentication is not STRICT"
policy_action="$(kubectl -n vault-cell get authorizationpolicy vault-allow-gateway-only -o jsonpath='{.spec.action}')"
policy_principal="$(kubectl -n vault-cell get authorizationpolicy vault-allow-gateway-only -o jsonpath='{.spec.rules[0].from[0].source.principals[0]}')"
[[ "$policy_action" == ALLOW && "$policy_principal" == cluster.local/ns/cell-01/sa/gateway-service ]] || fail "vault AuthorizationPolicy does not allow only the configured gateway principal"

if rbac_result="$(kubectl auth can-i get secrets -n vault-cell --as=system:serviceaccount:cell-01:rogue-service 2>&1)"; then
  :
else
  [[ "$rbac_result" == no ]] || fail "Kubernetes RBAC authorization check failed; the current kubeconfig user may need permission to impersonate the rogue ServiceAccount (result: $rbac_result)"
fi
[[ "$rbac_result" == no ]] || fail "expected Kubernetes RBAC denial for rogue-service reading vault-cell secrets; got: $rbac_result"
echo 'PASS: Kubernetes RBAC denied rogue-service access to secrets in vault-cell'

request() {
  local app="$1" result status body
  result="$(kubectl -n cell-01 exec "deploy/$app" -c curl -- sh -c "curl -sS --max-time 15 -w '\n%{http_code}' '$BASE'" 2>&1)" || true
  status="${result##*$'\n'}"; body="${result%$'\n'*}"
  printf '%s\n%s' "$status" "$body"
}
echo 'TEST 1 - Unauthorized access: rogue-service -> vault-service'
result="$(request rogue-service)"; status="${result%%$'\n'*}"; body="${result#*$'\n'}"
[[ "$status" == 403 && "$body" == *'RBAC: access denied'* ]] || fail "rogue expected HTTP 403 / RBAC: access denied; got HTTP $status, body: $body"
echo 'PASS: rogue-service received HTTP 403 RBAC: access denied'
echo 'TEST 2 - Authorized access: gateway-service -> vault-service'
result="$(request gateway-service)"; status="${result%%$'\n'*}"; body="${result#*$'\n'}"
[[ "$status" == 200 && "$body" == *'AccIDion Vault Service is running.'* ]] || fail "gateway expected HTTP 200 and vault response; got HTTP $status, body: $body"
echo 'PASS: gateway-service received HTTP 200 and expected vault response'
