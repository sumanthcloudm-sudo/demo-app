# POC 3 - AccIDion Cell Isolation

## Goal

This hands-on demo creates two Kubernetes namespaces (cells). The vault runs in namespace vault-cell; the gateway and an untrusted rogue client run in namespace cell-01.

The demo proves two different security controls:

1. Kubernetes RBAC denies the rogue ServiceAccount permission to read Secrets in vault-cell.
2. Istio STRICT mTLS and an AuthorizationPolicy allow gateway-service to call the vault. The gateway receives HTTP 200.

Calico enforces Kubernetes NetworkPolicy between namespaces. The POC uses a local kind cluster and does not require a cloud account.

Run all Git Bash commands from the repository root. The scripts use only ~/.kube/accidion-poc3 and require context kind-accidion-poc3. The kind cluster's actual name is poc3. The cluster name and kubeconfig context are deliberately different.

## 1. Install the required software (Windows)

Use Windows PowerShell for the installation commands in this section. After installing Git, open Git Bash for the remaining commands.

### 1.1 Git for Windows (Git Bash)

Purpose: Git Bash provides Bash, Git, curl, and the shell utilities used by the POC scripts.

In PowerShell:

    winget install --id Git.Git --exact

Close and reopen the terminal. Open Git Bash and verify:

    git --version
    bash --version
    curl --version

### 1.2 Docker Desktop

Purpose: Docker runs the Linux containers that kind uses as Kubernetes nodes and runs the application containers.

In PowerShell:

    winget install --id Docker.DockerDesktop --exact

Start Docker Desktop from the Windows Start menu. In Docker Desktop:

1. Open Settings > General and enable Use the WSL 2 based engine.
2. Make sure Docker is running Linux containers.
3. Select Apply & Restart if you changed a setting.

If WSL 2 is not installed, open PowerShell as Administrator and run wsl --install, then restart Windows and start Docker Desktop.

In Git Bash, verify Docker is using Linux containers:

    docker version
    docker info --format '{{.OSType}}'

The second command must print linux. Do not continue until Docker Desktop is running.

### 1.3 kubectl 1.36.0

Purpose: kubectl is the command-line client used to create and inspect Kubernetes resources. This POC uses a Kubernetes 1.36.0 kind node image; kubectl 1.36.0 matches that cluster version.

In PowerShell:

    New-Item -ItemType Directory -Force "$env:USERPROFILE\tools\kubectl" | Out-Null
    Invoke-WebRequest -Uri "https://dl.k8s.io/release/v1.36.0/bin/windows/amd64/kubectl.exe" -OutFile "$env:USERPROFILE\tools\kubectl\kubectl.exe"
    $tools = "$env:USERPROFILE\tools\kubectl"
    $oldPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($oldPath -notlike "*$tools*") {
      [Environment]::SetEnvironmentVariable("Path", "$oldPath;$tools", "User")
    }
    $env:Path = "$tools;$env:Path"
    kubectl version --client

This command installs the Windows AMD64 binary. For Windows ARM devices, download the matching ARM64 binary from the Kubernetes v1.36.0 release.

### 1.4 kind 0.32.0

Purpose: kind (Kubernetes IN Docker) creates the local Kubernetes cluster using Docker containers.

In PowerShell:

    New-Item -ItemType Directory -Force "$env:USERPROFILE\tools\kind" | Out-Null
    Invoke-WebRequest -Uri "https://kind.sigs.k8s.io/dl/v0.32.0/kind-windows-amd64" -OutFile "$env:USERPROFILE\tools\kind\kind.exe"
    $tools = "$env:USERPROFILE\tools\kind"
    $oldPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($oldPath -notlike "*$tools*") {
      [Environment]::SetEnvironmentVariable("Path", "$oldPath;$tools", "User")
    }
    $env:Path = "$tools;$env:Path"
    kind version

Close and reopen Git Bash after installing tools so it receives the updated Windows PATH. Verify all three tools:

    docker version
    kubectl version --client
    kind version

### 1.5 Get the POC repository

Purpose: The repository contains the kind configuration, Kubernetes YAML manifests, and scripts used in the four POC steps.

If you have not already cloned it:

    git clone https://github.com/sumanthcloudm-sudo/demo-app.git
    cd demo-app

If the repository is already on your laptop, open Git Bash in that repository folder and update it:

    git pull origin main

## 2. Create the local Kubernetes cluster

Purpose: This creates a single-node Kubernetes 1.36.0 cluster named poc3. The kind configuration disables kind's default CNI so Calico can provide pod networking and enforce NetworkPolicy.

The repository file kind-poc3.yaml contains the cluster configuration. Do not use an existing unrelated kind cluster for this POC.

In Git Bash, from the repository root:

    mkdir -p "$HOME/.kube"
    kind create cluster --name poc3 --image kindest/node:v1.36.0 --config kind-poc3.yaml --kubeconfig "$HOME/.kube/accidion-poc3" --wait 5m

The dedicated kubeconfig is created at ~/.kube/accidion-poc3. Rename its context to the exact name required by the POC scripts:

    kubectl --kubeconfig "$HOME/.kube/accidion-poc3" config rename-context kind-poc3 kind-accidion-poc3
    kubectl --kubeconfig "$HOME/.kube/accidion-poc3" config use-context kind-accidion-poc3
    kubectl --kubeconfig "$HOME/.kube/accidion-poc3" get nodes
    kind get clusters

Expected: context kind-accidion-poc3, kind cluster poc3, and node poc3-control-plane. The scripts deliberately refuse to fall back to the default kubeconfig.

## 3. Install Calico 3.32.1

Purpose: Calico is the CNI (Container Network Interface). It provides pod networking and enforces the Kubernetes NetworkPolicy rules in Step 2. The kind cluster was created with its default CNI disabled specifically for this installation.

These commands use the dedicated POC kubeconfig. Run them from Git Bash:

    export KUBECONFIG="$HOME/.kube/accidion-poc3"
    kubectl create -f https://raw.githubusercontent.com/projectcalico/calico/v3.32.1/manifests/v1_crd_projectcalico_org.yaml
    kubectl create -f https://raw.githubusercontent.com/projectcalico/calico/v3.32.1/manifests/tigera-operator.yaml
    kubectl -n tigera-operator rollout status deployment/tigera-operator --timeout=5m
    kubectl create -f https://raw.githubusercontent.com/projectcalico/calico/v3.32.1/manifests/custom-resources.yaml
    kubectl wait --for=condition=Available tigerastatus/calico --timeout=10m
    kubectl get nodes
    kubectl get pods -A -l k8s-app=calico-node

Wait until the node is Ready and the Calico node pod is Running. The custom-resources manifest uses the Calico pod network range 192.168.0.0/16, which matches kind-poc3.yaml.

## 4. Install Istio 1.32.2

Purpose: Istio adds a proxy sidecar to each application Pod. The proxies enforce encrypted mTLS connections and the gateway-only AuthorizationPolicy in Step 3.

Download the Windows AMD64 release using PowerShell:

    $archive = "$env:TEMP\istio-1.32.2-win-amd64.zip"
    Invoke-WebRequest -Uri "https://github.com/istio/istio/releases/download/1.32.2/istio-1.32.2-win-amd64.zip" -OutFile $archive
    New-Item -ItemType Directory -Force "$env:USERPROFILE\tools" | Out-Null
    Expand-Archive -Path $archive -DestinationPath "$env:USERPROFILE\tools" -Force

In Git Bash, add Istio to PATH and verify the client:

    export PATH="$HOME/tools/istio-1.32.2/bin:$PATH"
    istioctl version --remote=false

The client must report 1.32.2. Keep this Git Bash window open so the PATH setting remains available when running Step 3. For Windows ARM, use the matching ARM release archive from the Istio 1.32.2 release page.

## 5. Run the four POC steps

### Step 1 - Create isolated cells and workloads

Purpose: Creates namespaces cell-01 and vault-cell, the gateway and rogue ServiceAccounts, and the three Deployments. Before security policies are applied, both clients should be able to reach the vault.

    bash poc-3/step-1-create-isolated-cells/scripts/deploy-baseline.sh

Expected: all three Deployments become Ready and both baseline requests pass.

### Step 2 - Apply and verify Calico NetworkPolicy

Purpose: The default-deny policy blocks ingress to the vault namespace. The allow policy permits ingress from cell-01 to the vault on TCP port 5678. The verification script creates temporary test namespaces and Pods to prove that allowed traffic works and unrelated traffic is blocked; it removes those temporary namespaces when it exits.

    bash poc-3/step-2-network-policy/scripts/apply-network-policies.sh
    bash poc-3/step-2-network-policy/scripts/verify-environment.sh

Expected: Calico is healthy, DNS works, explicitly allowed traffic succeeds, and unrelated namespace ingress is blocked.

### Step 3 - Configure Istio mTLS and authorization

Purpose: Installs the Istio minimal profile, enables sidecar injection, restarts the three Deployments, and applies STRICT mTLS plus an AuthorizationPolicy that allows only the gateway ServiceAccount identity.

Make sure the Istio 1.32.2 bin directory is on PATH in this Git Bash window, then run:

    bash poc-3/step-3-istio-security/scripts/configure-istio.sh

Expected: all three application Pods show two ready containers (application plus istio-proxy), and the script confirms STRICT mTLS and gateway-only authorization.

### Step 4 - Run the two demo checks

Run these two commands separately from the repository root in Git Bash.

#### Test 1 - Kubernetes RBAC denial

Purpose: Checks whether the rogue ServiceAccount can read Secrets in vault-cell. The expected answer is no. kubectl returns exit code 1 for this denied authorization check; that is the expected result, not a test failure.

    kubectl --kubeconfig "$HOME/.kube/accidion-poc3" auth can-i get secrets -n vault-cell --as=system:serviceaccount:cell-01:rogue-service

Expected output:

    no

#### Test 2 - Authorized gateway request

Purpose: Sends an HTTP request from the gateway Pod to the vault through the Kubernetes Service. The expected result is the vault response and HTTP 200.

    kubectl --kubeconfig "$HOME/.kube/accidion-poc3" exec -n cell-01 deploy/gateway-service -c curl -- curl -fsS -w '\nHTTP: %{http_code}\n' http://vault-service.vault-cell.svc.cluster.local/

Expected output includes:

    AccIDion Vault Service is running.
    HTTP: 200

The RBAC impersonation test requires the kubeconfig user to have permission to impersonate the rogue ServiceAccount (normally a cluster administrator).

The automated script runs the same two checks after validating the cluster, Deployments, sidecars, ServiceAccounts, and Istio policies:

    bash poc-3/step-4-testing-demo/scripts/test-isolation.sh

## 6. Cleanup

Purpose: Deletes only the two namespaces labeled as owned by this POC. This removes the POC workloads and namespace-scoped policies. It does not delete the kind cluster, Calico, or Istio installation.

Run only when you have finished the demo:

    bash poc-3/step-4-testing-demo/scripts/cleanup.sh

To remove the entire local cluster as a separate final action, run:

    kind delete cluster --name poc3

## Version summary

| Component | Version used | Purpose |
|---|---:|---|
| Kubernetes kind node image | 1.36.0 | Local Kubernetes cluster |
| kubectl | 1.36.0 | Kubernetes command-line client |
| kind | 0.32.0 | Creates Kubernetes in Docker |
| Calico | 3.32.1 | CNI and NetworkPolicy enforcement |
| Istio / istioctl | 1.32.2 | Sidecar proxy, mTLS, and authorization |
| Docker Desktop | Current stable | Runs the kind node container |

## Official installation references

- [Docker Desktop for Windows](https://docs.docker.com/desktop/setup/install/windows-install/)
- [Kubernetes kubectl for Windows](https://v1-36.docs.kubernetes.io/docs/tasks/tools/install-kubectl-windows/)
- [kind quick start](https://kind.sigs.k8s.io/docs/user/quick-start)
- [Calico installation on kind](https://docs.tigera.io/calico/latest/getting-started/kubernetes/kind)
- [Istio 1.32.2 release](https://github.com/istio/istio/releases/tag/1.32.2)
