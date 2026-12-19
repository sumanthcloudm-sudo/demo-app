# POC 3 - AccIDion Cell Isolation

This four-step demo isolates a vault service in its own Kubernetes namespace, restricts ingress with Calico NetworkPolicy, and uses Istio mTLS and authorization to allow only `gateway-service` to call the vault. Commands below run from the repository root in Git Bash. The scripts use the dedicated kubeconfig `~/.kube/accidion-poc3` and require context `kind-accidion-poc3`; they do not fall back to the default kubeconfig.

## Prerequisites

- Windows with Docker Desktop running Linux containers, Git Bash, and internet access to download container images and Istio.
- `docker`, `kind`, `kubectl`, `curl`, and standard Git Bash utilities (`awk`, `grep`, `sed`, `wc`). Use `kubectl` 1.35, 1.36, or 1.37 with a Kubernetes 1.36.x kind cluster.
- The existing kind cluster `accidion-poc3`, a working Calico CNI with NetworkPolicy enforcement, and the dedicated kubeconfig at `~/.kube/accidion-poc3` with context `kind-accidion-poc3`. These steps do not create the cluster or install/replace its CNI.
- Permission to install Istio into that cluster. For the Kubernetes RBAC negative test, the current kubeconfig user must also be allowed to impersonate the POC ServiceAccount (typically a cluster administrator).
- Istio `istioctl` **1.32.2**. On this Windows/Git Bash setup, download the Windows release archive from PowerShell, extract it under your user tools directory, then add its `bin` directory to Git Bash's `PATH`:

  ```powershell
  $archive = "$env:TEMP\istio-1.32.2-win-amd64.zip"
  Invoke-WebRequest -Uri "https://github.com/istio/istio/releases/download/1.32.2/istio-1.32.2-win-amd64.zip" -OutFile $archive
  New-Item -ItemType Directory -Force "$env:USERPROFILE\tools" | Out-Null
  Expand-Archive -Path $archive -DestinationPath "$env:USERPROFILE\tools"
  ```

  In Git Bash, run:

  ```sh
  export PATH="$HOME/tools/istio-1.32.2/bin:$PATH"
  istioctl version --remote=false
  ```

  Confirm the client reports `1.32.2`. The Windows archive includes `istioctl.exe`; use the archive matching your Windows architecture. The official [Istio 1.32.2 release](https://github.com/istio/istio/releases/tag/1.32.2) provides platform archives.

Optionally verify the dedicated cluster and CNI prerequisites:

```sh
bash poc-3/step-2-network-policy/scripts/verify-environment.sh
```

This verification creates and removes temporary test namespaces. Run it only when temporary resources in the dedicated POC 3 cluster are acceptable; skip it if you require a strictly read-only check.

## Step 1 - Create isolated cells and workloads

Create `cell-01` and `vault-cell`, separate gateway and rogue ServiceAccounts, the two clients, and `vault-service`. The baseline script waits for readiness and confirms that both clients can initially reach the vault.

```sh
bash poc-3/step-1-create-isolated-cells/scripts/deploy-baseline.sh
```

## Step 2 - Apply NetworkPolicy

Apply default-deny ingress in `vault-cell`, then allow ingress to the vault only from pods in `cell-01`. The CNI verification checks DNS, allowed traffic, and blocked traffic from an unrelated namespace.

```sh
bash poc-3/step-2-network-policy/scripts/apply-network-policies.sh
bash poc-3/step-2-network-policy/scripts/verify-environment.sh
```

## Step 3 - Install Istio security

With `istioctl` 1.32.2 on `PATH`, install the minimal profile, enable sidecar injection in both namespaces, restart the workloads, and apply STRICT mTLS plus the gateway-only AuthorizationPolicy:

```sh
bash poc-3/step-3-istio-security/scripts/configure-istio.sh
```

The script confirms all three pods have two ready containers. `peer-authentication.yaml` sets `mtls.mode: STRICT` for `vault-service`; `authorization-policy.yaml` allows the identity `cluster.local/ns/cell-01/sa/gateway-service`. Other identities are denied.

## Step 4 - Run the demo tests

Run the HTTP and Kubernetes RBAC checks:

```sh
bash poc-3/step-4-testing-demo/scripts/test-isolation.sh
kubectl --kubeconfig "$HOME/.kube/accidion-poc3" auth can-i get secrets -n vault-cell --as=system:serviceaccount:cell-01:rogue-service
```

The script must report:

```text
PASS: rogue-service received HTTP 403 RBAC: access denied
PASS: gateway-service received HTTP 200 and expected vault response
```

The final `kubectl auth can-i` command must print `no` (kubectl exits with status 1 for a denied check); that is the expected Kubernetes RBAC denial for the rogue ServiceAccount. It is a read-only authorization check. The HTTP requests execute inside the already-running client pods and expect rogue HTTP 403 (`RBAC: access denied`) and gateway HTTP 200 (`AccIDion Vault Service is running.`).

## Cleanup

When the demo is complete, remove only the two namespaces labeled as owned by this POC. The cleanup script leaves the kind cluster, Calico, and Istio installed:

```sh
bash poc-3/step-4-testing-demo/scripts/cleanup.sh
```
