# POC 3: Zero-Trust Service and Cell Isolation

**Code repository:** [github.com/sumanthcloudm-sudo/demo-app](https://github.com/sumanthcloudm-sudo/demo-app).

Please open this repository, then open the poc-3 folder and go through the step folders in order.

The YAML files for each step are in these folders:

- Step 1: `poc-3/step-1-create-isolated-cells/workloads`
- Step 2: `poc-3/step-2-network-policy/network-policies`
- Step 3: `poc-3/step-3-istio-security/istio`

## POC 3 Overview

In AccIDion, customer tenants and sensitive services, such as the password vault, sit in separate isolated areas called cells. By default, no traffic passes between cells unless it is explicitly allowed. This POC builds a small local version of that rule.

We create two cells, `cell-01` for a regular customer and `vault-cell` for the vault. We then prove that an unauthorized caller is blocked (403) and an authorized caller gets through (200). Everything runs on your laptop in a local Kubernetes cluster, with no cloud account needed.

## Terminology

**Kubernetes (K8s):** A system that runs containers and manages them.

**kind (Kubernetes in Docker):** Runs a full Kubernetes cluster inside a Docker container on your laptop. Our control-plane container is `poc3-control-plane`.

**Namespace:** A labeled section inside the cluster. `cell-01` and `vault-cell` are our two cells.

**Pod:** The smallest thing Kubernetes runs. Our pods are `gateway-service`, `rogue-service` and `vault-service`.

**ServiceAccount:** The identity a pod carries. Istio reads it to decide who is calling.

**NetworkPolicy:** A Kubernetes rule that controls which pods can send traffic to which pods. This is Layer 1.

**Istio:** A service mesh that puts a proxy, called a sidecar, next to each pod and enforces rules on all traffic. This is Layer 2.

**Sidecar:** The Istio proxy beside each pod. `2/2 Ready` means the app and its sidecar are both running.

**mTLS (mutual TLS):** Both sides of a connection prove their identity with certificates. In STRICT mode, unencrypted traffic is refused.

**SPIFFE identity:** Istio’s name for a pod’s identity, such as `cluster.local/ns/cell-01/sa/gateway-service`.

**AuthorizationPolicy:** The Istio rule that says who may call a service. Ours allows only the gateway into `vault-service`.

**403 RBAC: access denied:** Istio’s response when it blocks a caller.

**Deployment:** A recipe that keeps a pod running. `deploy/rogue-service` in a command refers to it.

**YAML file:** A text file describing what you want in the cluster. `kubectl apply -f` creates what it describes.

**curl:** A command that sends a web request from the terminal. Our tests use it.

**CNI:** The plugin that connects pods. Not every CNI enforces NetworkPolicy, so we test that blocking works.

## Prerequisites

- **Ubuntu:** any recent Ubuntu, with admin rights.
- **Mac:** a recent macOS, with admin rights.
- **Windows:** Windows 10 or 11, with admin rights, and WSL 2 with Ubuntu. Run all remaining commands in the Ubuntu terminal, not PowerShell.

Also needed: about 8 GB of free RAM, 20 GB of free disk space, and an internet connection.

## Install Each Tool and Check Its Version

Install the required tools in the order shown below. Choose the instructions for your operating system. Run each command separately and wait for it to finish before running the next command. After installing each tool, run its check command before moving to the next tool.

### 1. Git

Git is used to clone and manage the GitHub repository.

- **Ubuntu and Windows (in the Ubuntu/WSL2 terminal):**
  ```bash
  sudo apt-get update
  sudo apt-get install -y git
  git --version
  ```
- **Mac:**
  ```bash
  brew install git
  git --version
  ```

**Version check:** `git --version`. Confirm that Git prints a version number.

### 2. Docker

Docker runs the containers that make up the local Kubernetes cluster. Docker must be running before you create the kind cluster.

- **Ubuntu:** Run each command separately:
  ```bash
  curl -fsSL https://get.docker.com | sudo sh
  sudo usermod -aG docker $USER
  ```
  Log out and back in (or restart your WSL2 session) so the group change takes effect. Then start Docker if it is not already running:
  ```bash
  sudo systemctl enable --now docker
  ```
- **Mac:** Install Docker Desktop:
  ```bash
  brew install --cask docker
  ```
  Open Docker from Applications and wait until Docker has started.
- **Windows:** Use Docker Desktop with WSL2 integration enabled, or install Docker Engine inside Ubuntu/WSL2 using the Ubuntu instructions above.

**Version and running checks:** Run:
```bash
docker --version
docker info
```
The first command prints the installed Docker version. The second confirms that the Docker daemon is running. If `docker info` cannot connect to the daemon, start Docker before continuing.

### 3. kind

kind creates the local Kubernetes cluster inside Docker.

- **Ubuntu and Windows (in the Ubuntu/WSL2 terminal):** Run each command separately:
  ```bash
  curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.27.0/kind-linux-amd64
  sudo install -o root -g root -m 0755 kind /usr/local/bin/kind
  ```
- **Mac:**
  ```bash
  brew install kind
  ```

**Version check:** Run:
```bash
kind version
```
Confirm that the command prints the installed kind version.

### 4. kubectl

kubectl is the command-line tool used to communicate with the Kubernetes cluster.

- **Ubuntu and Windows (in the Ubuntu/WSL2 terminal):** Run each command separately:
  ```bash
  curl -LO https://dl.k8s.io/release/v1.34.0/bin/linux/amd64/kubectl
  sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl
  ```
- **Mac:**
  ```bash
  brew install kubectl
  ```

**Version check:** Run:
```bash
kubectl version --client
```
Confirm that the command prints the kubectl client version.

### 5. istioctl

istioctl is the Istio command-line tool used to install and manage the Istio service mesh. In this POC, Istio provides the Layer 2 service-to-service security controls.

- **Ubuntu and Windows (in the Ubuntu/WSL2 terminal):** Download and extract Istio:
  ```bash
  curl -L https://istio.io/downloadIstio | sh -
  ```
  Enter the versioned folder created by the download (replace `1.XX.X` with the actual folder name), install the CLI, and return to the repository folder:
  ```bash
  cd istio-1.XX.X
  sudo install -m 0755 bin/istioctl /usr/local/bin/istioctl
  cd ..
  ```
- **Mac:** Use Homebrew:
  ```bash
  brew install istioctl
  ```

**Version check:** Run:
```bash
istioctl version --remote=false
```
This checks the local istioctl client. It does not require Istio to be installed in the cluster yet.

### Installation notes

- **curl** is used by the Linux installation commands. Check it with `curl --version`. It is normally available on recent Ubuntu and macOS installations.
- **Mac users:** Install Homebrew first if it is not already installed; Homebrew is required for the Mac installation commands above. Check it with `brew --version`.
- **Windows users:** Run the Linux commands in the Ubuntu/WSL2 terminal, not PowerShell, unless the instruction specifically says Docker Desktop.
- If a version command says `command not found`, the tool is not installed correctly or its installation folder is not on your PATH. Resolve that before continuing.
- The version numbers printed may differ from the examples or versions shown in this README. The important point is that each command completes and reports an installed version.
  
## Steps 1 to 4: Files and Commands

Run these from the `demo-app` folder. Open each file listed under a step, then run the commands in that step.

### Step 1: Create the two cells and pods

Open these files, in this order:

1. `poc-3/step-1-create-isolated-cells/workloads/vault-service.yaml`: the vault pod in `vault-cell`.
2. `poc-3/step-1-create-isolated-cells/workloads/gateway-service.yaml`: the authorized client pod in `cell-01`.
3. `poc-3/step-1-create-isolated-cells/workloads/rogue-service.yaml`: the unauthorized client pod in `cell-01`.
4. `poc-3/step-1-create-isolated-cells/workloads/service-accounts.yaml`: one ServiceAccount per client pod.

Run these commands:

```bash
kubectl create namespace cell-01
kubectl create namespace vault-cell
kubectl apply -f poc-3/step-1-create-isolated-cells/workloads/
kubectl get pods -n cell-01
```

```bash
kubectl get pods -n vault-cell
```

**What each command does:**

| Command | Purpose |
|---|---|
| `kubectl create namespace cell-01` | Creates the `cell-01` namespace, which acts as the first isolated cell for the gateway and rogue client pods. |
| `kubectl create namespace vault-cell` | Creates the `vault-cell` namespace, which holds the protected vault service pod. |
| `kubectl apply -f poc-3/step-1-create-isolated-cells/workloads/` | Reads and applies the Kubernetes YAML manifests in the workloads directory. This creates the vault, gateway, and rogue workloads and their ServiceAccounts as defined in those files. |
| `kubectl get pods -n cell-01` | Lists the pods in the `cell-01` namespace so you can check the gateway and rogue pods' status. |
| `kubectl get pods -n vault-cell` | Lists the pods in the `vault-cell` namespace so you can check the vault pod's status. |

**Why are there two namespaces?** They separate the client workloads from the protected vault workload. This creates the two isolated cells used in the later NetworkPolicy and Istio security steps.

**Command options:** `-f` tells `kubectl apply` which YAML file or directory to use. `-n` selects the namespace for the pod listing.

**Expected results:** `namespace/cell-01 created`, `namespace/vault-cell created`, a `created` line for each object, and pods showing `Running`.

### Step 2: Layer 1, default-deny NetworkPolicy

Open these files, in this order:

1. `poc-3/step-2-network-policy/network-policies/default-deny.yaml`: blocks all traffic into `vault-cell`.
2. `poc-3/step-2-network-policy/network-policies/allow-cell-01.yaml`: allows traffic only from `cell-01`.

Run these commands:

```bash
kubectl apply -f poc-3/step-2-network-policy/network-policies
kubectl get networkpolicy -n vault-cell
```

**What each command does:**

| Command | Purpose |
|---|---|
| `kubectl apply -f poc-3/step-2-network-policy/network-policies` | Reads and applies the NetworkPolicy YAML files in this directory. This creates the default-deny rule and the rule that allows traffic from `cell-01` to the vault. |
| `kubectl get networkpolicy -n vault-cell` | Lists the NetworkPolicy resources in the `vault-cell` namespace so you can verify that the policies were created. |

**Command parts:** `kubectl` runs the Kubernetes command-line tool; `apply` creates or updates resources from YAML; `-f` specifies the file or directory to read; `get networkpolicy` lists NetworkPolicy resources; and `-n vault-cell` limits the listing to the `vault-cell` namespace.

Expected: `networkpolicy.networking.k8s.io/default-deny-ingress` and `allow-cell-01-to-vault` in the list. The default-deny policy blocks ingress by default, while the allow policy creates the specific exception for traffic from `cell-01`.

### Step 3: Layer 2, Istio mTLS and AuthorizationPolicy

Open these files, in this order:

1. `poc-3/step-3-istio-security/istio/peer-authentication.yaml`: sets mTLS to STRICT in `vault-cell`.
2. `poc-3/step-3-istio-security/istio/authorization-policy.yaml`: allows only the gateway identity into `vault-service`.

Run these commands:

```bash
istioctl install --set profile=minimal -y
kubectl label namespace cell-01 istio-injection=enabled
kubectl label namespace vault-cell istio-injection=enabled
kubectl rollout restart deploy -n cell-01
kubectl rollout restart deploy -n vault-cell
kubectl apply -f poc-3/step-3-istio-security/istio/peer-authentication.yaml
kubectl apply -f poc-3/step-3-istio-security/istio/authorization-policy.yaml
kubectl get peerauthentication,authorizationpolicy -A
```

**What each command does:**

| Command | Purpose |
|---|---|
| `istioctl install --set profile=minimal -y` | Installs the Istio service mesh in the Kubernetes cluster using the minimal profile. |
| `kubectl label namespace cell-01 istio-injection=enabled` | Enables automatic Istio sidecar injection for newly created pods in `cell-01`. |
| `kubectl label namespace vault-cell istio-injection=enabled` | Enables automatic Istio sidecar injection for newly created pods in `vault-cell`. |
| `kubectl rollout restart deploy -n cell-01` | Restarts deployments in `cell-01` so their pods are recreated with Istio sidecars. |
| `kubectl rollout restart deploy -n vault-cell` | Restarts deployments in `vault-cell` so their pods are recreated with Istio sidecars. |
| `kubectl apply -f poc-3/step-3-istio-security/istio/peer-authentication.yaml` | Applies the PeerAuthentication policy, which requires STRICT mTLS in `vault-cell`. |
| `kubectl apply -f poc-3/step-3-istio-security/istio/authorization-policy.yaml` | Applies the AuthorizationPolicy that permits the gateway identity to access `vault-service`. |
| `kubectl get peerauthentication,authorizationpolicy -A` | Lists PeerAuthentication and AuthorizationPolicy resources across all namespaces to verify they were created. |

**Why are the namespace labels and restarts needed?** The labels enable sidecar injection for newly created pods. Restarting the existing deployments recreates their pods so Istio can inject the Envoy sidecar. Each injected application pod should then show `2/2` in the READY column: one application container and one Istio sidecar.

Expected: `Installation complete`, `labeled` for each namespace, `restarted` for each deployment, and both policies created. After the restart, each application pod shows `2/2` in the READY column.

### Step 4: Test and demo

Run these two tests to verify that the Istio AuthorizationPolicy blocks the unauthorized caller and allows the authorized gateway.

**Test 1: Rogue service must be blocked**

```bash
kubectl exec -n cell-01 deploy/rogue-service -- curl -s -w "\\nHTTP %{http_code}\\n" http://vault-service.vault-cell.svc.cluster.local
```

**Command explained one part at a time:**

| Part | What it means |
|---|---|
| `kubectl` | Runs the Kubernetes command-line tool. |
| `exec` | Runs a command inside a running container in a pod. |
| `-n cell-01` | Selects the `cell-01` namespace. |
| `deploy/rogue-service` | Tells kubectl to find a pod belonging to the `rogue-service` Deployment. |
| `--` | Marks the end of kubectl options. Everything after it is the command to run inside the container. |
| `curl` | Sends an HTTP request to the vault service. |
| `-s` | Runs curl silently, hiding its progress meter. |
| `-w` | Tells curl to print additional output after the response. |
| `"\\nHTTP %{http_code}\\n"` | Prints a newline, the text `HTTP`, the returned HTTP status code, and another newline. `%{http_code}` is replaced by the actual status code. |
| `http://vault-service.vault-cell.svc.cluster.local` | The vault service's internal Kubernetes DNS address: service name `vault-service`, namespace `vault-cell`, and cluster DNS domain. |

**Overall:** This command sends a request from the rogue-service pod to the vault service and prints the response status. The expected result is `RBAC: access denied` and `HTTP 403`, showing that Istio's AuthorizationPolicy blocks the rogue service.

Expected: `RBAC: access denied`, then `HTTP 403`. Istio denies the rogue service because its identity is not allowed by the AuthorizationPolicy.

**Test 2: Gateway service must be allowed**

```bash
kubectl exec -n cell-01 deploy/gateway-service -- curl -s -w "\\nHTTP %{http_code}\\n" http://vault-service.vault-cell.svc.cluster.local
```

**Command explained one part at a time:**

| Part | What it means |
|---|---|
| `kubectl` | Runs the Kubernetes command-line tool. |
| `exec` | Runs a command inside a running container in a pod. |
| `-n cell-01` | Selects the `cell-01` namespace. |
| `deploy/gateway-service` | Tells kubectl to find a pod belonging to the `gateway-service` Deployment. |
| `--` | Marks the end of kubectl options. Everything after it is the command to run inside the container. |
| `curl` | Sends an HTTP request to the vault service. |
| `-s` | Runs curl silently, hiding its progress meter. |
| `-w` | Tells curl to print additional output after the response. |
| `"\\nHTTP %{http_code}\\n"` | Prints a newline, the text `HTTP`, the returned HTTP status code, and another newline. `%{http_code}` is replaced by the actual status code. |
| `http://vault-service.vault-cell.svc.cluster.local` | The vault service's internal Kubernetes DNS address: service name `vault-service`, namespace `vault-cell`, and cluster DNS domain. |

**Overall:** This command sends a request from the authorized gateway-service pod to the vault service and prints the response status. The expected result is `HTTP 200`, showing that the gateway identity is permitted by the Istio AuthorizationPolicy.

Expected: `HTTP 200`. The gateway is authorized to access the vault service.

**Demo summary:** rogue gets 403 (blocked), while gateway gets 200 (allowed). These tests demonstrate that the Istio AuthorizationPolicy distinguishes between an unauthorized caller and the authorized gateway identity.
