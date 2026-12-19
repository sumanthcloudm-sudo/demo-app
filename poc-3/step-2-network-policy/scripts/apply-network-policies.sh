#!/usr/bin/env bash
set -Eeuo pipefail
POC3_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
POC3_KUBECONFIG="${HOME:?HOME must be set by Git Bash}/.kube/accidion-poc3"
export KUBECONFIG="$POC3_KUBECONFIG"
[[ -f "$POC3_KUBECONFIG" ]] || { echo "Missing dedicated kubeconfig: $POC3_KUBECONFIG" >&2; exit 2; }
KUBECTL_BIN="$(command -v kubectl)"
kubectl() { "$KUBECTL_BIN" --kubeconfig "$POC3_KUBECONFIG" "$@"; }
[[ "$(kubectl config current-context)" == kind-accidion-poc3 ]] || { echo 'Wrong POC 3 context' >&2; exit 2; }
kubectl apply -f "$POC3_ROOT/step-2-network-policy/network-policies/default-deny.yaml"
kubectl apply -f "$POC3_ROOT/step-2-network-policy/network-policies/allow-cell-01.yaml"
echo 'NetworkPolicies applied. Run verify-environment.sh to validate CNI enforcement.'
