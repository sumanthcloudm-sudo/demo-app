#!/usr/bin/env bash
set -Eeuo pipefail

KIND_CLUSTER='poc3'
CONTEXT='kind-accidion-poc3'
POC3_KUBECONFIG="\${HOME:?HOME must be set by Git Bash}/.kube/accidion-poc3"
export KUBECONFIG="$POC3_KUBECONFIG"
fail() { echo "FAIL: $*" >&2; exit 1; }
for tool in docker kind kubectl; do command -v "$tool" >/dev/null 2>&1 || fail "required command '$tool' is missing"; done
[[ -f "$POC3_KUBECONFIG" ]] || fail "dedicated POC 3 kubeconfig '$POC3_KUBECONFIG' does not exist; refusing to use the default kubeconfig"
docker info >/dev/null 2>&1 || fail 'Docker Engine is unavailable'
docker_platform="$(docker info --format '{{.OSType}}|{{.OperatingSystem}}')"
[[ "$docker_platform" == linux\|*Docker\ Desktop* ]] || fail "Docker Desktop Linux containers are required; engine reports '$docker_platform'"
docker version
kind version
kubectl version --client
echo "Using dedicated kubeconfig: $KUBECONFIG"
[[ "$(kubectl config current-context)" == "$CONTEXT" ]] || fail "wrong context; expected $CONTEXT"
kind get clusters | grep -Fx "$KIND_CLUSTER" >/dev/null || fail "kind cluster $KIND_CLUSTER does not exist"
kubectl_minor="$(kubectl version --client | awk '/^Client Version:/ { version=$3; sub(/^v/, "", version); split(version, parts, "."); print parts[2]; exit }')"
[[ "$kubectl_minor" =~ ^[0-9]+$ ]] && (( kubectl_minor >= 35 && kubectl_minor <= 37 )) || fail "kubectl 1.35-1.37 is required for this Kubernetes 1.36 cluster; found minor $kubectl_minor"

node_versions="$(kubectl get nodes -o jsonpath='{range .items[*]}{.status.nodeInfo.kubeletVersion}{"\n"}{end}')"
[[ -n "$node_versions" ]] || fail 'no nodes found'
while IFS= read -r version; do [[ "$version" == v1.36.* ]] || fail "expected Kubernetes 1.36.x, found $version"; done <<< "$node_versions"
kubectl wait nodes --all --for=condition=Ready --timeout=5m
calico_ns="$(kubectl get daemonsets -A -l k8s-app=calico-node -o jsonpath='{.items[0].metadata.namespace}')"
[[ -n "$calico_ns" ]] || fail 'Calico node DaemonSet not found'
kubectl -n "$calico_ns" rollout status daemonset/calico-node --timeout=5m
kubectl -n "$calico_ns" rollout status deployment/calico-kube-controllers --timeout=5m
kubectl wait --for=condition=Available tigerastatus/calico --timeout=5m
kubectl get nodes -o wide

suffix="$$"
TARGET_NS="poc3-net-target-$suffix"
ALLOW_NS="poc3-net-allow-$suffix"
DENY_NS="poc3-net-deny-$suffix"
cleanup() {
  kubectl delete namespace "$TARGET_NS" "$ALLOW_NS" "$DENY_NS" --ignore-not-found --wait=false >/dev/null 2>&1 || true
}
trap cleanup EXIT
kubectl create namespace "$TARGET_NS"
kubectl create namespace "$ALLOW_NS"
kubectl label namespace "$ALLOW_NS" poc3-network-role=allow
kubectl create namespace "$DENY_NS"

kubectl run netpol-target -n "$TARGET_NS" --image=busybox:1.36.1 --restart=Never \
  --labels=app=netpol-target --command -- sh -c 'mkdir -p /www; printf "accidion-netpol-ok\n" >/www/index.html; exec httpd -f -p 8080 -h /www'
kubectl run allowed-client -n "$ALLOW_NS" --image=busybox:1.36.1 --restart=Never --command -- sh -c 'sleep 600'
kubectl run unrelated-client -n "$DENY_NS" --image=busybox:1.36.1 --restart=Never --command -- sh -c 'sleep 600'
kubectl wait -n "$TARGET_NS" --for=condition=Ready pod/netpol-target --timeout=180s
kubectl wait -n "$ALLOW_NS" --for=condition=Ready pod/allowed-client --timeout=180s
kubectl wait -n "$DENY_NS" --for=condition=Ready pod/unrelated-client --timeout=180s

kubectl apply -f - <<EOF
apiVersion: v1
kind: Service
metadata:
  name: netpol-target
  namespace: $TARGET_NS
spec:
  selector:
    app: netpol-target
  ports:
    - name: http
      port: 80
      targetPort: 8080
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: deny-by-default
  namespace: $TARGET_NS
spec:
  podSelector: {}
  policyTypes: [Ingress]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-designated-namespace
  namespace: $TARGET_NS
spec:
  podSelector:
    matchLabels:
      app: netpol-target
  policyTypes: [Ingress]
  ingress:
    - from:
        - namespaceSelector:
            matchLabels:
              poc3-network-role: allow
      ports:
        - protocol: TCP
          port: 8080
EOF

kubectl exec -n "$ALLOW_NS" allowed-client -- nslookup kubernetes.default.svc.cluster.local >/dev/null || fail 'DNS lookup failed from a pod'
TARGET_IP="$(kubectl -n "$TARGET_NS" get pod netpol-target -o jsonpath='{.status.podIP}')"
[[ -n "$TARGET_IP" ]] || fail 'target pod has no IP'
allowed_body="$(kubectl exec -n "$ALLOW_NS" allowed-client -- wget -T 5 -qO- "http://$TARGET_IP:8080/")" || fail 'authorized pod-to-pod request failed'
[[ "$allowed_body" == accidion-netpol-ok ]] || fail "allow client returned unexpected body: $allowed_body"
echo 'PASS: DNS works and explicitly allowed cross-namespace pod traffic succeeds.'

if kubectl exec -n "$DENY_NS" unrelated-client -- wget -T 5 -qO- "http://$TARGET_IP:8080/" >/dev/null 2>&1; then
  fail 'unrelated namespace reached the protected pod; NetworkPolicy is not enforcing ingress deny.'
fi
echo 'PASS: NetworkPolicy blocked ingress from the unrelated namespace.'
echo 'PASS: Calico, node readiness, DNS, allowed pod traffic, and denied pod traffic verified.'
