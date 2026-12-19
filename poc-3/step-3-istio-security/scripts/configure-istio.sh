#!/usr/bin/env bash
set -Eeuo pipefail
POC3_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
POC3_KUBECONFIG="${HOME:?HOME must be set by Git Bash}/.kube/accidion-poc3"
export KUBECONFIG="$POC3_KUBECONFIG"
[[ -f "$POC3_KUBECONFIG" ]] || { echo "Missing dedicated kubeconfig: $POC3_KUBECONFIG" >&2; exit 2; }
KUBECTL_BIN="$(command -v kubectl)"
kubectl() { "$KUBECTL_BIN" --kubeconfig "$POC3_KUBECONFIG" "$@"; }
[[ "$(kubectl config current-context)" == kind-accidion-poc3 ]] || { echo 'Wrong POC 3 context' >&2; exit 2; }
istioctl install --set profile=minimal -y
kubectl label namespace cell-01 istio-injection=enabled --overwrite
kubectl label namespace vault-cell istio-injection=enabled --overwrite
kubectl -n cell-01 rollout restart deployment/gateway-service deployment/rogue-service
kubectl -n vault-cell rollout restart deployment/vault-service
for target in 'cell-01 gateway-service' 'cell-01 rogue-service' 'vault-cell vault-service'; do
  read -r ns app <<< "$target"
  kubectl -n "$ns" rollout status "deployment/$app" --timeout=240s
  pod="$(kubectl -n "$ns" get pod -l "app=$app" -o jsonpath='{.items[0].metadata.name}')"
  names="$(kubectl -n "$ns" get pod "$pod" -o jsonpath='{.spec.containers[*].name} {.spec.initContainers[*].name}')"
  [[ "$names" == *istio-proxy* ]] || { echo "$ns/$app has no injected istio-proxy ($names)" >&2; exit 1; }
  app_container="$(kubectl -n "$ns" get pod "$pod" -o jsonpath='{.spec.containers[0].name}')"
  app_ready="$(kubectl -n "$ns" get pod "$pod" -o "jsonpath={.status.containerStatuses[?(@.name==\"$app_container\")].ready}")"
  proxy_ready="$(kubectl -n "$ns" get pod "$pod" -o 'jsonpath={.status.containerStatuses[?(@.name=="istio-proxy")].ready}{.status.initContainerStatuses[?(@.name=="istio-proxy")].ready}')"
  [[ "$app_ready" == true && "$proxy_ready" == true ]] || { echo "$ns/$app is not ready with its Istio sidecar (app=$app_ready proxy=$proxy_ready)" >&2; exit 1; }
done
kubectl apply -f "$POC3_ROOT/step-3-istio-security/istio/peer-authentication.yaml"
kubectl apply -f "$POC3_ROOT/step-3-istio-security/istio/authorization-policy.yaml"
mode="$(kubectl -n vault-cell get peerauthentication vault-strict-mtls -o jsonpath='{.spec.mtls.mode}')"
[[ "$mode" == STRICT ]] || { echo 'Applied PeerAuthentication is not STRICT' >&2; exit 1; }
echo 'PASS: all three workloads are 2/2 Ready; STRICT mTLS and gateway-only authorization applied.'
