#!/usr/bin/env bash
set -Eeuo pipefail
KIND_CLUSTER='poc3'
CONTEXT='kind-accidion-poc3'
POC3_KUBECONFIG="\${HOME:?HOME must be set by Git Bash}/.kube/accidion-poc3"
export KUBECONFIG="$POC3_KUBECONFIG"
command -v kind >/dev/null 2>&1 || { echo 'Refusing cleanup: kind is required to validate the cluster.' >&2; exit 2; }
command -v kubectl >/dev/null 2>&1 || { echo 'Refusing cleanup: kubectl is required.' >&2; exit 2; }
[[ -f "$POC3_KUBECONFIG" ]] || { echo "Refusing cleanup: dedicated POC 3 kubeconfig '$POC3_KUBECONFIG' does not exist; default kubeconfig will not be used." >&2; exit 2; }
KUBECTL_BIN="$(command -v kubectl)"
kubectl() { "$KUBECTL_BIN" --kubeconfig "$POC3_KUBECONFIG" "$@"; }
ACTUAL="$(kubectl config current-context)" || { echo "Refusing cleanup: cannot read context from '$POC3_KUBECONFIG'." >&2; exit 2; }
[[ "$ACTUAL" == "$CONTEXT" ]] || { echo "Refusing cleanup: dedicated kubeconfig context is '$ACTUAL'; expected $CONTEXT." >&2; exit 2; }
kind get clusters | grep -Fx "$KIND_CLUSTER" >/dev/null || { echo "Refusing cleanup: kind cluster '$KIND_CLUSTER' not found." >&2; exit 2; }
declare -A namespace_owners=()
for ns in cell-01 vault-cell; do
  owner="$(kubectl get namespace "$ns" -o jsonpath='{.metadata.labels.poc}' 2>/dev/null || true)"
  if [[ "$owner" == accidion-poc3 ]]; then
    namespace_owners["$ns"]="$owner"
  elif kubectl get namespace "$ns" >/dev/null 2>&1; then
    echo "Refusing to delete $ns: it is not labeled poc=accidion-poc3." >&2
    exit 3
  fi
done
for ns in cell-01 vault-cell; do
  if [[ "\${namespace_owners[$ns]:-}" == accidion-poc3 ]]; then
    kubectl delete namespace "$ns" --wait=true
  fi
done
echo 'Deleted only namespaces labeled poc=accidion-poc3. The kind cluster and CNI were left intact.'
