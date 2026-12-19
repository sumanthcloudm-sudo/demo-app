#!/usr/bin/env bash
set -Eeuo pipefail
POC3_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CONTEXT='kind-accidion-poc3'
POC3_KUBECONFIG="${HOME:?HOME must be set by Git Bash}/.kube/accidion-poc3"
export KUBECONFIG="$POC3_KUBECONFIG"
[[ -f "$POC3_KUBECONFIG" ]] || { echo "Missing dedicated kubeconfig: $POC3_KUBECONFIG" >&2; exit 2; }
KUBECTL_BIN="$(command -v kubectl)"
kubectl() { "$KUBECTL_BIN" --kubeconfig "$POC3_KUBECONFIG" "$@"; }
[[ "$(kubectl config current-context)" == "$CONTEXT" ]] || { echo "Expected context $CONTEXT" >&2; exit 2; }
for ns in cell-01 vault-cell; do
  if kubectl get namespace "$ns" >/dev/null 2>&1; then
    [[ "$(kubectl get namespace "$ns" -o jsonpath='{.metadata.labels.poc}')" == accidion-poc3 ]] || { echo "Refusing to modify unowned namespace $ns" >&2; exit 4; }
  fi
done
kubectl apply -f "$POC3_ROOT/step-1-create-isolated-cells/namespaces/namespaces.yaml"
kubectl apply -f "$POC3_ROOT/step-1-create-isolated-cells/workloads/service-accounts.yaml"
for app in vault-service gateway-service rogue-service; do
  kubectl apply -f "$POC3_ROOT/step-1-create-isolated-cells/workloads/$app.yaml"
done
kubectl -n vault-cell rollout status deployment/vault-service --timeout=180s
for app in gateway-service rogue-service; do
  kubectl -n cell-01 rollout status "deployment/$app" --timeout=180s
  body="$(kubectl -n cell-01 exec "deploy/$app" -c curl -- curl -fsS --retry 12 --retry-connrefused --retry-delay 2 --max-time 10 http://vault-service.vault-cell.svc.cluster.local/)"
  [[ "$body" == *'AccIDion Vault Service is running.'* ]] || { echo "Baseline request failed for $app" >&2; exit 1; }
  echo "PASS: $app reached vault before security policies"
done
