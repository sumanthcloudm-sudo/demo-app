# POC 2 — GitOps with Argo CD and Automatic PR Preview Environments

**GitHub Repository:** https://github.com/sumanthcloudm-sudo/demo-app


## How to Open and Navigate the POC 2 Files on GitHub

Follow these steps if you are opening this project for the first time.

1. **Open the GitHub repository.** Click the repository link above: https://github.com/sumanthcloudm-sudo/demo-app. This takes you to the main project page.
2. **Open the Code tab.** On the repository page, select **Code** if it is not already selected. Make sure the branch selector shows **main**. The file and folder list displayed below is the repository's top-level contents.
3. **Open the POC 2 documentation.** In the top-level file list, find **POC2-README.md** and click its filename. This opens the complete POC 2 guide. Read it from the first heading to the final section, in order. Use the page's scroll bar or your mouse wheel to continue down; do not stop after the first screen.
4. **Use the README's section headings.** The guide is organized into numbered steps. Read each step in sequence so that you understand the objective, files, setup, implementation, verification, and demo procedure. To jump to a particular topic, use the headings/navigation shown by GitHub, or press **Ctrl+F** in your browser and search for a heading such as `Step 2`, `Step 3`, or `Test 1`.
5. **Open the implementation files when the README refers to them.** Return to the repository's **Code** tab and open the folders/files using the paths below. On GitHub, click a folder name to enter it, then click the required file to view its contents.

| What you want to inspect | Where to click in the repository |
|---|---|
| Argo CD staging Application configuration | `argocd` → `staging-application.yaml` |
| Automatic Pull Request preview ApplicationSet | `argocd` → `pr-previews.yaml` |
| Kubernetes staging Deployment | `deploy` → `staging` → `deployment.yaml` |
| Kubernetes staging Service | `deploy` → `staging` → `service.yaml` |
| Preview environment helper script | `preview.sh` in the repository's top-level list |
| GitHub Actions workflow files | `.github` → `workflows` |

6. **Understand which file to open first.** If your purpose is to understand or present POC 2, start with **POC2-README.md** and read it completely. The YAML and script files listed above are supporting implementation files; open them when you reach the matching explanation in the README or when you need to verify the actual configuration.
7. **Return to the README at any time.** Use the repository link above, select **POC2-README.md** again, and continue from the section where you stopped.

**Important:** Opening or reading these files on GitHub only displays the project documentation and source configuration. It does not install software, execute commands, create Kubernetes resources, or start a preview environment. Follow the relevant instructions in the README separately when you intend to reproduce or test the POC.


## 1. Objective

This step organizes the Kubernetes deployment manifests in the GitHub repository so they can be used as the desired state for an Argo CD GitOps deployment. Keeping the Deployment and Service definitions in version control makes the application's Kubernetes configuration reviewable and gives Argo CD a repository location to monitor in the next step.

## 2. Implementation Performed

The repository contains Kubernetes manifests under `deploy/staging/`: `deployment.yaml` defines the application workload and `service.yaml` defines its in-cluster network endpoint. The `staging` folder groups the configuration intended for the staging environment and provides a clear path for a later Argo CD configuration to reference.

## 3. Repository Folder Structure

```text
demo-app/
└── deploy/
    └── staging/
        ├── deployment.yaml
        └── service.yaml
```

## 4. Files Implemented

### `deploy/staging/deployment.yaml`

This Kubernetes Deployment is named `demo-app`. It declares **4 replicas** and uses the **RollingUpdate** strategy, with `maxSurge: 1` and `maxUnavailable: 1`. Its selector matches pods labeled `app: demo-app`, and its pod template applies that same label so the Deployment can manage those pods.

The pod runs a container named `demo-app` from the digest-pinned image `ghcr.io/sumanthcloudm-sudo/demo-app@sha256:0305867552f37d8c0711392ba76b6d5de9c3968c70cacc942ffd7b840a3e13cb`. The container declares port **8080**, named `http`. The manifest also sets `revisionHistoryLimit: 0` and includes the pod annotation `gitops-source-sha: "99f1381b969f3b4234745de80d17df1801486795"`.

### `deploy/staging/service.yaml`

This Kubernetes Service is named `demo-app` and has type **ClusterIP**, which provides an endpoint reachable from within the cluster. It selects pods labeled `app: demo-app`. Its `http` port is **8080** and forwards traffic to target port **`http`**, the name of the container port declared by the Deployment.

## 5. Implementation Explanation

The Deployment maintains the requested four application pods and applies the configured rolling update behavior when its pod template changes. Its label selector ties those managed pods to the `app: demo-app` label.

The Service uses that same label to find the application pods and gives other workloads inside the cluster a stable service endpoint on port 8080. Because the target is named `http`, it maps to the Deployment container's port named `http` (8080).

## 6. Verification

The repository includes `scripts/deploy-signed.sh`, which applies the Deployment (after substituting an image value into a temporary copy), applies the Service, checks rollout status, and lists matching Deployment, pod, and Service resources. The commands present in that script are:

```sh
kubectl apply -f "$TMP"
kubectl apply -f deploy/staging/service.yaml
kubectl rollout status deployment/demo-app --timeout=3m
kubectl get deployment,pods,service -l app=demo-app
```

No captured output or result for these commands is recorded in the repository. Therefore, successful deployment or rollout is not claimed here. These commands document the available deployment verification procedure; they are not evidence that the manifests have already been verified in a cluster.

## 7. Implementation Outcome

The staging Deployment and Service manifests are present in version control and describe the application workload and its internal service access. In Step 2, Argo CD can be configured to monitor this repository path and synchronize these manifests into the staging namespace. The current manifests do not specify a `metadata.namespace`; the namespace will need to be selected by the Argo CD application configuration or supplied during deployment. Argo CD setup and automatic deployment are not implemented in this step.

---

# Step 2 — Install Argo CD and Set Up Auto-Sync (staging)

## 1. Purpose

Argo CD is a continuous-delivery controller for Kubernetes. GitOps means Git stores the desired application configuration and an in-cluster controller keeps Kubernetes aligned with that configuration. This POC installs Argo CD in the existing kind cluster so it can read the staging manifests, compare them with the live cluster, and deploy changes. The checked-in staging configuration is [`argocd/staging-application.yaml`](argocd/staging-application.yaml).

Workflow:

```text
Developer → GitHub repository → Argo CD detects changes → Kubernetes cluster → Application deployment
```

The developer commits a reviewed change to the GitHub `main` branch. Argo CD periodically checks the repository (and may also receive a webhook notification if configured), reads the YAML under `deploy/staging/`, and compares that desired state with the cluster. With automated sync, Argo CD applies detected changes without a person manually pressing Sync. Pruning allows it to remove resources that were managed by the Application but later removed from Git. Self-healing lets it correct drift when a managed live resource is changed outside Git. Argo CD runs the reconciliation inside the cluster and deploys the application resources to `staging`.

POC 1 builds and signs the application container image and uses Kyverno to verify signatures at admission. POC 2's Argo CD handles delivery of the manifest and digest-pinned image reference; it does not replace image signing or admission verification. GitHub Actions may build, test, sign, and update the reviewed image reference in Git, but should not separately run `kubectl apply` for the same staging resources. Having both CI and Argo CD deploy those objects creates competing sources of change and Argo CD may revert direct edits.

The staging manifest values below reflect the checked-in Application. Installation instructions are included as a reproduction guide for other users; examples remain illustrative unless identified as actual output.

## 2. Prerequisites and software

Required tools are Docker Desktop (Windows/macOS) or Docker Engine (Ubuntu), kind, kubectl, and Git, plus access to the existing cluster and GitHub repository. Docker runs the kind nodes; kind manages the local cluster; kubectl inspects and configures Kubernetes; Git provides repository access. Helm is **not required** because Argo CD is installed from Kubernetes manifests. The Argo CD CLI is optional; all installation and verification below use kubectl.

The repository's POC 1 setup documentation pins kind `v0.31.0` and kubectl client `v1.35.0`; these are the only project versions used below. No other installed version is asserted. Docker, Git, kind, kubectl and Argo CD versions must be checked on the machine following these instructions. Skip installation commands for tools already installed; still run their version checks. Official references: [Docker Engine on Ubuntu](https://docs.docker.com/engine/install/ubuntu/), [Docker Desktop on Windows](https://docs.docker.com/desktop/setup/install/windows-install/), [Docker Desktop on macOS](https://docs.docker.com/desktop/setup/install/mac-install/), [kind quick start](https://kind.sigs.k8s.io/docs/user/quick-start/), and [kubectl installation](https://kubernetes.io/docs/tasks/tools/).

### Windows 10/11 — PowerShell

Open **PowerShell**. Install Git and Docker Desktop with winget, then launch Docker Desktop from the Start menu and wait for the engine to start. The POC 1 repository instructions pin kind and kubectl to the versions shown here. These downloads are for Windows x64:

```powershell
winget install --exact --id Git.Git --accept-package-agreements --accept-source-agreements
winget install --exact --id Docker.DockerDesktop --accept-package-agreements --accept-source-agreements
$Bin = Join-Path $HOME 'bin'
New-Item -ItemType Directory -Force $Bin | Out-Null
Invoke-WebRequest https://kind.sigs.k8s.io/dl/v0.31.0/kind-windows-amd64 -OutFile "$Bin\kind.exe"
Invoke-WebRequest https://dl.k8s.io/release/v1.35.0/bin/windows/amd64/kubectl.exe -OutFile "$Bin\kubectl.exe"
$env:Path = "$Bin;$env:Path"
git --version
docker --version
docker info
kind version
kubectl version --client
```

The PATH assignment applies only to the current PowerShell window; add `$Bin` to your user PATH to keep it. `docker --version` prints the client version. `docker info` contacts the daemon and must show both client and server sections. `kind version`, `kubectl version --client`, and `git --version` print their respective versions. Expected examples (not evidence from this POC): kind output includes `kind v0.31.0`; kubectl reports client `v1.35.0`; Git reports a `git version ...` string. An absent command usually means it is not on PATH; reopen PowerShell after installation or fix PATH. If winget is unavailable, use the linked official installers.

Command notes: the two `winget install` lines install Git and Docker Desktop. `$Bin` sets the destination folder and `New-Item` creates it if needed. The two `Invoke-WebRequest` lines download the POC-pinned Windows binaries. Setting `$env:Path` makes those downloads available in this shell. The remaining lines print versions or check whether the Docker daemon is running.

### Ubuntu/Linux — Bash

Open **Bash**. The commands below target Ubuntu. On another Linux distribution, use that distribution's package manager and Docker's official instructions. On Ubuntu, install Docker Engine using Docker's official apt repository. This also installs Git and the download utilities:

```bash
sudo apt-get update
sudo apt-get install -y ca-certificates curl git
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc" | sudo tee /etc/apt/sources.list.d/docker.sources >/dev/null
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo systemctl enable --now docker
```

Install the project-pinned kind and kubectl binaries. The architecture check supports amd64 and ARM64:

```bash
case "$(uname -m)" in
  x86_64) ARCH=amd64 ;;
  aarch64|arm64) ARCH=arm64 ;;
  *) echo "Unsupported Linux architecture: $(uname -m)"; exit 1 ;;
esac
curl -fsSLo /tmp/kind "https://kind.sigs.k8s.io/dl/v0.31.0/kind-linux-${ARCH}"
sudo install -o root -g root -m 0755 /tmp/kind /usr/local/bin/kind
KUBECTL_VERSION=v1.35.0
curl -fsSLo /tmp/kubectl "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${ARCH}/kubectl"
sudo install -o root -g root -m 0755 /tmp/kubectl /usr/local/bin/kubectl
git --version
docker --version
sudo docker info
kind version
kubectl version --client
kubectl version
```

`systemctl` starts Docker now and at boot. `docker --version` prints the client; `sudo docker info` verifies the daemon is reachable and prints server details. `kind version` and `kubectl version --client` print local tool versions. `kubectl version` also requests the Kubernetes server version and therefore confirms kubectl can reach the selected cluster. The project-pinned kind and kubectl versions come from POC 1; use a kubectl client within one minor version of the server. Expected examples (not actual results): kind `v0.31.0`, kubectl client `v1.35.0`; server version is environment-specific and must be read from the actual cluster. If Docker permission is denied, use `sudo` for Docker checks or configure Docker's non-root access and start a new login session.

Command notes: the first `apt-get update` refreshes Ubuntu's package index; `apt-get install` adds Git, curl, and certificate utilities. `install -d` creates the apt key directory; `curl` downloads Docker's signing key; `chmod` makes that key readable to apt. The `echo ... | tee` pipeline registers Docker's official apt source for this Ubuntu release and architecture. The second `apt-get update` reads that new source; the next install adds Docker Engine and its CLI/runtime plugins. `systemctl enable --now` starts Docker immediately and on future boots. The `case` block selects the matching binary architecture. Each `curl` downloads one binary; `install` places it in `/usr/local/bin` with executable permissions. The `KUBECTL_VERSION` variable selects the repository-pinned client release. The final commands verify Git, Docker, kind, kubectl, and the reachable Kubernetes server.

### macOS — Terminal (Bash or Zsh)

Open **Terminal** using Bash or Zsh. Install Homebrew if it is not present by following [Homebrew's installation instructions](https://brew.sh/). Install Docker Desktop and Git with Homebrew, then launch Docker Desktop and wait for it to become ready. The Docker cask installs the application; choose the Intel or Apple silicon build appropriate for the Mac if installing from the [official Mac setup page](https://docs.docker.com/desktop/setup/install/mac-install/) instead.

If Homebrew is not installed, its official installer can be started with:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

Follow the installer's prompts and apply the PATH instructions it prints before continuing.

```bash
brew install --cask docker
brew install git
open -a Docker
```

Download the project-pinned kind and kubectl binaries. The commands choose Intel (`amd64`) or Apple silicon (`arm64`) based on `uname -m`:

```bash
mkdir -p "$HOME/bin"
case "$(uname -m)" in
  arm64) KIND_ARCH=arm64; KUBE_ARCH=arm64 ;;
  x86_64) KIND_ARCH=amd64; KUBE_ARCH=amd64 ;;
  *) echo "Unsupported Mac architecture: $(uname -m)"; exit 1 ;;
esac
curl -fsSLo "$HOME/bin/kind" "https://kind.sigs.k8s.io/dl/v0.31.0/kind-darwin-${KIND_ARCH}"
curl -fsSLo "$HOME/bin/kubectl" "https://dl.k8s.io/release/v1.35.0/bin/darwin/${KUBE_ARCH}/kubectl"
chmod +x "$HOME/bin/kind" "$HOME/bin/kubectl"
export PATH="$HOME/bin:$PATH"
git --version
docker --version
docker info
kind version
kubectl version --client
kubectl version
```

The PATH assignment applies to the current shell. Add `export PATH="$HOME/bin:$PATH"` to `~/.zshrc` or `~/.bashrc` to keep it. `docker --version` checks the client; `docker info` verifies the engine is reachable and prints server details. `kind version`, `kubectl version --client`, `kubectl version`, and `git --version` check tool versions and cluster connectivity. Git install is shown through Homebrew; macOS Command Line Tools may also provide Git. Expected examples (not actual results): kind `v0.31.0`, kubectl client `v1.35.0`; the Kubernetes server version is specific to the existing cluster.

Command notes: `brew install --cask docker` installs Docker Desktop; `brew install git` installs Git; `open -a Docker` launches Docker Desktop. `mkdir -p` creates the tools folder if needed. The `case` block selects the matching Mac CPU architecture. `curl` downloads the matching pinned binaries; `chmod +x` makes them executable. `export PATH` makes them available in this shell. The final commands check versions and Docker/Kubernetes connectivity.

Do not install Helm for this procedure: Argo CD will be installed from its official Kubernetes manifest. The Argo CD CLI is optional and is not part of the required tool list. Installation and version results must be recorded from the machine where the steps are actually run.

## 3. Reuse and verify the existing kind cluster

Do **not** run `kind create cluster` for Step 2. The checked-in cluster setup script names the existing cluster `signing-demo` and selects context `kind-signing-demo`; reuse that cluster.

The POC 1 setup script names the existing cluster `signing-demo` and context `kind-signing-demo`. **Do not run `kind create cluster` here.** Start Docker first, then run the block for your terminal. These checks do not create or modify Kubernetes resources. `kubectl config use-context` only changes which cluster the local kubectl client addresses.

```powershell
docker info
kind get clusters
kubectl config get-contexts
kubectl config current-context
kubectl config use-context kind-signing-demo
kubectl config current-context
kubectl version
kubectl get nodes -o wide
kubectl cluster-info
```

```bash
docker info                    # On Ubuntu, use: sudo docker info if required
kind get clusters
kubectl config get-contexts
kubectl config current-context
kubectl config use-context kind-signing-demo
kubectl config current-context
kubectl version
kubectl get nodes -o wide
kubectl cluster-info
```

| Command | What it does and why | Successful result / if it fails |
|---|---|---|
| `docker info` | Contacts the Docker daemon used by kind. On Linux, add `sudo` if this user does not have Docker socket permission. | Output includes both client and server information. If it reports that it cannot connect, start Docker Desktop or the Docker Engine service before continuing. |
| `kind get clusters` | Lists local kind clusters known to the current Docker provider. | The list includes `signing-demo`. If absent, check Docker, the user account, and Docker context; do not create another cluster. |
| `kubectl config get-contexts` | Lists contexts in the current kubeconfig. | The list includes `kind-signing-demo`. If absent, confirm the correct user/kubeconfig and whether the existing cluster is accessible. |
| `kubectl config current-context` | Shows which context kubectl currently uses. | After selecting the context, it prints `kind-signing-demo`. If it prints something else, use the next command before querying cluster resources. |
| `kubectl config use-context kind-signing-demo` | Selects the existing kind cluster in the local kubeconfig; it does not create a cluster or change cluster resources. | Prints `Switched to context "kind-signing-demo"` (wording may vary). If the context is unknown, stop and resolve the missing context. |
| `kubectl version` | Reports both kubectl client and Kubernetes API server versions; run after selecting the context to verify API connectivity. | Shows Client and Server version information. If the server version cannot be retrieved, verify Docker, cluster status, and context. |
| `kubectl get nodes -o wide` | Queries the API server for cluster nodes and their status. | At least the control-plane node appears with `STATUS` `Ready`. If the command cannot connect, check context and Docker; if the node is `NotReady`, inspect node details/events before installing Argo CD. |
| `kubectl cluster-info` | Confirms that kubectl can reach the Kubernetes API and reports core service endpoints. | Prints the Kubernetes control-plane endpoint. Connection refused/timeouts indicate context, cluster, or network trouble. |

**Expected example only – illustrative, not an actual result:** `kind get clusters` lists `signing-demo`; `kubectl config current-context` prints `kind-signing-demo`; and `kubectl get nodes` includes a node with `STATUS` `Ready`. Names/counts may vary with `kind-poc3.yaml`.

Illustrative output shape:

```text
$ kind get clusters
signing-demo
$ kubectl config current-context
kind-signing-demo
$ kubectl get nodes
NAME                         STATUS   ROLES           AGE   VERSION
signing-demo-control-plane   Ready    control-plane   ...   v1.x.y
```

`v1.x.y` and `...` are placeholders, not reported versions or measurements.

If the context name does not exist, stop and inspect `kind get clusters` and `kubectl config get-contexts` rather than creating another cluster. The existing setup script `scripts/create-cluster.sh` is for initial POC 1 creation; do not rerun it as part of Step 2.

## 4. Install Argo CD in the existing cluster

### Current installation status

**Status: Installation and implementation reported complete on the owner's PC two days ago.** The commands below are a reproduction guide for other users setting up Argo CD in the existing kind cluster; they are not a request to reinstall this installation. Use the manager verification section after the installation procedure to capture the actual context, server image/version, resource status and Application health. The reproduction procedure follows Argo CD's [official installation instructions](https://argo-cd.readthedocs.io/en/stable/getting_started/) and uses the official stable installation manifest. The upstream `stable` URL changes over time; for repeatable installations, choose and pin a reviewed release.

Argo CD runs as pods and Services inside the Kubernetes cluster. Installing it into the already existing kind cluster lets it monitor Git and reconcile Kubernetes resources in that same cluster. `argocd` is a namespace: a logical grouping that keeps Argo CD's own components separate from the application's `staging` namespace.

### Step A — Select the existing cluster

Run in the matching terminal:

```powershell
kubectl config use-context kind-signing-demo
```

```bash
kubectl config use-context kind-signing-demo
```

This selects the existing cluster context in kubeconfig. It does not create a new cluster. Confirm with `kubectl config current-context` before proceeding.

### Step B — Create the Argo CD namespace

This idempotent command creates `argocd` if needed and safely applies the same namespace definition if it already exists:

```bash
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
```

Use the same command in PowerShell:

```powershell
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
```

`kubectl create namespace ... --dry-run=client -o yaml` builds the namespace YAML locally without creating it yet; the pipe sends that YAML to `kubectl apply -f -`, which creates or updates it. This avoids an error when the namespace already exists. `argocd` holds Argo CD's controllers, API server, and supporting services; the app is deployed separately to `staging`.

### Step C — Install from the official Argo CD manifest

Run the platform-appropriate command:

```powershell
kubectl apply -n argocd --server-side --force-conflicts -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
```

```bash
kubectl apply -n argocd --server-side --force-conflicts -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
```

`kubectl apply` creates/updates the resources described by the downloaded manifest. `-n argocd` sets the namespace for namespaced objects. `-f URL` tells kubectl to fetch the manifest from the official Argo CD stable branch. The manifest includes Argo CD's Kubernetes custom resource definitions (CRDs), RBAC, Deployments, StatefulSets, Services, and supporting configuration. `--server-side` asks the API server to perform field management; this avoids client-side apply annotation-size limits for large CRDs. `--force-conflicts` takes ownership of conflicting fields. It is appropriate for a clean first install or an intentional upgrade where you accept that ownership; do not use it to hide unexpected ownership conflicts on resources managed by something else.

The `stable` URL moves as Argo CD releases change. It does not pin a version. For repeatable installations, select and review a specific release manifest, then record its tag/digest. Do not assume this reproduction procedure's current stable image matches the image installed on another machine.

### Step D — Wait for Deployments

The following command is the same in PowerShell, Bash, and Zsh:

```bash
kubectl wait --for=condition=Available deployment --all -n argocd --timeout=5m
```

`--for=condition=Available` waits for each selected Deployment to have enough available replicas to serve according to its readiness settings; `deployment --all` selects every Argo CD Deployment; `-n argocd` scopes the check; `--timeout=5m` stops waiting after five minutes. A successful run reports `condition met`. A timeout means at least one Deployment did not become Available in time; inspect pods, events, and deployment details below rather than declaring success.

After the wait succeeds, use the manager verification commands in Section 8 to inspect the installed version and Argo CD resources.

## 5. GitHub source and authentication

The Application uses:

- Repository: `https://github.com/sumanthcloudm-sudo/demo-app.git`
- Branch: `main`
- Manifest directory: `deploy/staging/`
- Destination: the same cluster as Argo CD (`https://kubernetes.default.svc`), namespace `staging`

The manifest refers to the public HTTPS repository directly. It does not configure a GitHub token, SSH key, repository Secret, or `repo-creds` Secret. No repository credential names or values are present in this Application file. For a public repository, Argo CD can fetch manifests anonymously over HTTPS. If the repository is made private, configure repository credentials in Argo CD using a Kubernetes Secret or the supported Argo CD repository settings; store the secret securely and never commit or print its token/password. The checked-in evidence does not establish that private-repository credentials exist.

## 6. Staging Application configuration

This is the complete content of the checked-in [`argocd/staging-application.yaml`](argocd/staging-application.yaml):

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: demo-app-staging
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://github.com/sumanthcloudm-sudo/demo-app.git
    targetRevision: main
    path: deploy/staging
  destination:
    server: https://kubernetes.default.svc
    namespace: staging
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
```

Field guide:

- `apiVersion` and `kind` identify this Kubernetes custom resource as an Argo CD `Application`.
- `metadata.name` is the Argo CD app name, `demo-app-staging`. `metadata.namespace: argocd` stores the Application object alongside the Argo CD installation.
- `spec.project: default` assigns the app to Argo CD's default project.
- `source.repoURL`, `targetRevision`, and `path` tell Argo CD where the desired YAML lives: the GitHub repository, branch `main`, directory `deploy/staging`.
- `destination.server: https://kubernetes.default.svc` selects the cluster in which Argo CD itself is running. `destination.namespace: staging` sends the rendered resources to that namespace.
- `syncPolicy.automated` enables reconciliation without a person pressing Sync. `prune: true` lets Argo CD delete resources it previously applied from this app when those resources are removed from the source directory. Review Git changes carefully because deleting a manifest can delete the live resource.
- `selfHeal: true` tells Argo CD to correct live drift back to the Git-defined state.
- `CreateNamespace=true` asks Argo CD to create the destination namespace if it does not already exist.

To create or reconcile the Application from this file after the Argo CD CRDs are installed:

```powershell
kubectl apply -f argocd/staging-application.yaml
```

The same command works in Bash or Zsh:

```bash
kubectl apply -f argocd/staging-application.yaml
```

`kubectl apply -f` submits the checked-in Application custom resource to the current cluster. Applying the same file again updates the declaration; it does not create another cluster. Run it only after Argo CD's CRDs are installed and after confirming the current context is `kind-signing-demo`. The repository contains the manifest, but runtime Application status remains unverified.

## 7. How automatic synchronization works

Argo CD periodically refreshes the configured Git source and can also receive repository change notifications when webhooks are configured. It compares the resources in `main:deploy/staging` with resources in the staging namespace. When the Application is `OutOfSync`, its automated policy applies the Git version. If someone changes a managed live object directly, `selfHeal` causes Argo CD to reconcile it back to the repository version. When a resource manifest is deleted from Git, `prune: true` permits Argo CD to remove the corresponding resource it manages.

This is a pull-based GitOps flow: Git is the desired-state source and Argo CD performs deployment. GitHub Actions should build, test, and publish artifacts, then update reviewed manifests or report checks. It should **not** also run `kubectl apply` for the same staging resources, because that creates a second deployment controller and can race or be overwritten by Argo CD. The existing POC 1 script `scripts/deploy-signed.sh` directly applies Kubernetes YAML; do not use it to deploy staging while this Argo CD Application manages those same objects.

## 8. Installed Argo CD Version and Verification Results

The project owner reports that Argo CD installation and implementation were completed on their PC two days ago. The exact server image/version and command output have not been supplied in this document. The following read-only commands let a manager collect and review the actual state on that PC. Run them in PowerShell, Bash, or Zsh after confirming the intended kubeconfig is available; do not treat the expected format below as actual evidence.

~~~bash
kubectl config current-context
kubectl get deployment argocd-server -n argocd -o jsonpath='{.spec.template.spec.containers[0].image}'
kubectl get deployments -n argocd
kubectl get pods -n argocd -o wide
kubectl get services -n argocd
kubectl get applications.argoproj.io -n argocd
kubectl get application demo-app-staging -n argocd
~~~

| Check | What a successful result shows |
|---|---|
| Current context | The output should identify the existing cluster context, `kind-signing-demo`. |
| Server image | Prints the argocd-server image reference. Record the actual tag or digest as the installed server version; do not substitute a version from the reproduction instructions. |
| Deployments | READY and AVAILABLE replica counts show whether Argo CD components are available. |
| Pods | READY and STATUS show container readiness and pod phase; wide output also shows node placement. Review RESTARTS for repeated failures. |
| Services | Lists Argo CD in-cluster services, including argocd-server and its ports. |
| Applications | Lists the Argo CD Applications. The staging Application should appear as demo-app-staging. |
| Staging Application | Shows the Application's sync and health columns. Synced means live resources match Git; Healthy means Argo CD reports the resources healthy. |

**Expected output format only — illustrative, not actual results:**

~~~text
Current context: kind-signing-demo
argocd-server image: quay.io/argoproj/argocd:<installed-tag-or-digest>
Deployment: READY and AVAILABLE replicas meet the desired count
Pods: READY containers; STATUS Running
Services: argocd-server and supporting services listed
Application: demo-app-staging   SYNC STATUS Synced   HEALTH STATUS Healthy
~~~

Replace this example with command output from the user's PC when recording evidence for review. No particular image version, replica count, or successful sync/health result is claimed here.

## 9. Brief troubleshooting

| Issue | First check |
|---|---|
| kubectl is not found | Install kubectl or add its location to PATH, then reopen the terminal. |
| Context or cluster is unavailable | Check Docker, kind get clusters, and kubectl config get-contexts; select kind-signing-demo. Do not create another cluster. |
| Argo CD pods or deployments are not ready | Inspect kubectl get pods -n argocd -o wide, kubectl describe pod, and namespace events before making changes. |
| Application is not Synced or Healthy | Check the staging Application details, repository URL/branch/path, and staging resource events. |

---

# Step 3 — Configure Automatic PR Preview Environments with ApplicationSet

## 1. Objective and architecture

The Step 3 implementation artifacts in this repository are `argocd/pr-previews.yaml` and `preview.sh`. The guide below explains their checked-in behavior; it does not claim that a particular PR preview was created or verified.

An automatic pull-request (PR) preview environment is an isolated Kubernetes namespace where a reviewer can inspect an application associated with an eligible PR. Argo CD ApplicationSet uses a GitHub Pull Request generator to discover open PRs and create one Argo CD Application per qualifying PR. In this repository, the PR must carry the `preview` label.

```text
PR opened and labeled preview
        ↓
ApplicationSet polls GitHub (every 60 seconds)
        ↓
Argo CD creates demo-app-pr-<number>
        ↓
Application targets namespace pr-<number>
        ↓
Argo CD dashboard lists the generated Application
```

For example, PR 123 maps to Application `demo-app-pr-123` and namespace `pr-123`. The label is an explicit opt-in filter so every open PR does not automatically receive a preview environment. The ApplicationSet controller checks GitHub using a Kubernetes Secret reference, then generates and manages the Application resources. `CreateNamespace=true` lets the generated Application create its destination namespace.

### What is preview.sh and Why Do We Use It?

`preview.sh` is a Bash automation script that connects GitHub Pull Requests, Git, Kubernetes and Argo CD in one command. It asks GitHub CLI for open PRs labeled `preview`, chooses the highest-numbered eligible PR by default, derives its PR number, namespace and Argo CD Application name, then uses Git and kubectl to update and verify the preview workflow. It waits for the matching Application and namespace, checks that the deployed source commit and replica count match expectations, waits for rollout/pod readiness, and opens that Application's Argo CD dashboard page.

```text
GitHub PR creation → Add preview label → Run preview.sh → Detect latest eligible PR →
Check Argo CD Application → Verify deployment and pods → Open Argo CD dashboard
```

The script reduces manual work by selecting a PR, forming names such as `pr-123` and `demo-app-pr-123`, checking synchronization and readiness consistently, and opening the right dashboard view. ApplicationSet is responsible for discovering labeled PRs and generating their Argo CD Applications; `preview.sh` automates PR selection, deployment checks and dashboard access. Developers create Pull Requests separately—the script does not create them.

The script can also edit the tracked staging replica setting, commit tracked changes when needed, and push to `main`. Review the working tree before running it; detailed execution behavior is documented below.

## 2. Existing ApplicationSet configuration

The checked-in configuration is [`argocd/pr-previews.yaml`](argocd/pr-previews.yaml):

```yaml
apiVersion: argoproj.io/v1alpha1
kind: ApplicationSet
metadata:
  name: demo-app-pr-previews
  namespace: argocd
spec:
  goTemplate: true
  goTemplateOptions: ["missingkey=error"]
  generators:
    - pullRequest:
        github:
          owner: sumanthcloudm-sudo
          repo: demo-app
          labels: ["preview"]
          tokenRef:
            secretName: github-pr-token
            key: token
        requeueAfterSeconds: 60
  template:
    metadata:
      name: 'demo-app-pr-{{.number}}'
      annotations:
        argocd.argoproj.io/compare-options: ServerSideDiff=true,IncludeMutationWebhook=true
      finalizers:
        - resources-finalizer.argocd.argoproj.io
    spec:
      project: default
      source:
        repoURL: https://github.com/sumanthcloudm-sudo/demo-app.git
        targetRevision: main
        path: deploy/staging
      destination:
        server: https://kubernetes.default.svc
        namespace: 'pr-{{.number}}'
      syncPolicy:
        automated:
          prune: true
          selfHeal: true
        syncOptions:
          - CreateNamespace=true
        managedNamespaceMetadata:
          labels:
            app.kubernetes.io/instance: 'demo-app-pr-{{.number}}'
          annotations:
            argocd.argoproj.io/tracking-id: 'demo-app-pr-{{.number}}:/Namespace:/pr-{{.number}}'
```

Important settings:

- The Pull Request generator connects to owner `sumanthcloudm-sudo`, repository `demo-app`.
- `labels: ["preview"]` filters discovery to open PRs with the exact label. Without it, the generator does not create that PR's Application.
- `requeueAfterSeconds: 60` schedules another GitHub check after 60 seconds; discovery is not necessarily immediate.
- `tokenRef` reads key `token` from Secret `github-pr-token` in namespace `argocd`. This is the token used for PR discovery. It should have only the read access needed to inspect the repository/PR metadata. Never put a PAT value in Git or this README.
- The repository contains the Secret reference but no Secret manifest or PAT provisioning command. Secret existence and permissions are not confirmed by repository files. Check existence without revealing contents with `kubectl get secret github-pr-token -n argocd`; do not query or print Secret data.
- `goTemplate: true` enables expressions such as `{{.number}}`; `missingkey=error` makes missing template data fail clearly.
- The generated Application name is `demo-app-pr-<number>` and destination namespace is `pr-<number>`. Both derive from the PR number.
- `destination.server` targets the cluster where Argo CD runs. `CreateNamespace=true` allows the generated Application to create the destination namespace. Namespace labels and the tracking annotation associate that namespace with its Application.
- Automated sync, pruning and self-healing keep each generated Application aligned with its declared source and manage drift/deleted resources.
- The source has `targetRevision: main` and `path: deploy/staging`. The PR label controls Application generation; it does **not** select the PR's feature branch. Under this actual template, each generated Application reads the configured manifests from `main`.

To register the checked-in ApplicationSet in Argo CD during initial setup, apply its manifest from the repository root after the ApplicationSet CRD is available:

```bash
kubectl apply -f argocd/pr-previews.yaml
```

This creates or updates the ApplicationSet object; it is a one-time configuration step, separate from running the preview script for a PR. Do not commit a PAT value into the manifest.

## 3. Prerequisites and authentication

Run [`preview.sh`](preview.sh) from the repository root. It requires Bash, Git, GitHub CLI (`gh`), kubectl configured for the existing `kind-signing-demo` context, curl, and the existing Argo CD/kind cluster. It also uses standard shell utilities (`awk`, `grep`, `sed`, `sort`, `sleep`, and `mktemp`). The script does not invoke Docker or kind directly; Docker supports the underlying kind cluster. It does not require the Argo CD CLI.

Check versions and authentication before using the workflow:

```bash
bash --version
git --version
gh --version
kubectl version --client
kubectl config current-context
curl --version
docker --version
docker info
kind version
kind get clusters
gh auth status
git remote -v
```

The context should be `kind-signing-demo`. Docker/kind checks concern the existing cluster; the script does not create one. `gh auth status` confirms the GitHub CLI login used by `gh api`. Git's origin credentials must permit the script's push to `main`; check write access and branch protections. This GitHub CLI login and Git push access are separate from the ApplicationSet's PAT Secret.

The ApplicationSet token reference is for PR discovery and should be read-only. The repository does not document exact token scopes or include the Secret value. The script itself pushes commits to `origin main`, so its Git credentials require write access. Never print, paste, or commit credentials.

**Shell compatibility:** the script uses Bash and GNU-style `sed -i`; its final browser-opening command invokes `powershell.exe`. As checked in, it is oriented to a compatible Bash environment such as Git Bash on Windows with PowerShell available. The final opener is not a native Linux/macOS command, and macOS BSD `sed` may not accept the script's `sed -i` syntax. This guide does not claim the unmodified script runs unchanged on those platforms.

## 4. `preview.sh` execution order

From the repository root, the default command is `bash preview.sh`. The script does not create a PR; create the PR and add its label separately in GitHub.

1. Checks that the active Git branch is `main`; otherwise it exits.
2. Runs `git pull --rebase --autostash --quiet origin main` to update from remote `main`, rebasing and temporarily stashing local changes if needed.
3. Uses paginated `gh api` to retrieve open PRs, filters for the `preview` label, extracts PR numbers and sorts them numerically descending.
4. Counts eligible open preview PRs. This count is the expected replica count. If the count is zero, the script exits.
5. Selects the highest-numbered eligible PR by default. An optional argument such as `bash preview.sh 123` selects a specific eligible PR. It rejects a number that is not in the eligible list.
6. Derives namespace `pr-<number>` and Application `demo-app-pr-<number>`.
7. Checks for the replicas field in `deploy/staging/deployment.yaml` and changes its value to the count of eligible open preview PRs using `sed`.
8. Runs `git add -u` to stage changed tracked files. If staged changes exist, it commits them with message `Automatic GitOps deployment update`, then pushes `origin main`.
9. Fetches remote `main` and determines the expected source SHA. If the latest commit message begins `Deploy signed image for `, it uses that commit's parent SHA for the check.
10. Polls for the selected Argo CD Application and preview namespace every five seconds, up to 180 seconds.
11. Requests an Argo CD refresh by updating the Application refresh annotation; it retries this every 15 seconds while waiting.
12. Checks the Deployment in the selected namespace until its `gitops-source-sha` and replica count match expectations. It polls every five seconds, up to 20 minutes; on timeout it prints Application and pod diagnostics.
13. Runs `kubectl rollout status deployment/demo-app` with a five-minute timeout, waiting for rollout/readiness.
14. Lists namespace resources with `kubectl get all`.
15. Starts `kubectl port-forward` for `argocd-server` on an automatically assigned local port. It parses the port-forward log and uses curl to check local reachability.
16. Builds `http://localhost:<assigned-port>/applications/argocd/demo-app-pr-<number>`, opens it with `powershell.exe`, waits on the port-forward process, and uses an exit trap to stop port forwarding and remove its temporary log.

Important: the script can edit a tracked manifest, create a commit, and push to `main`. `git add -u` stages all changed tracked files, not just the replica line. Review `git status` and ensure unrelated edits are not present before running it. The PR is created outside this script.

## 5. User workflow

1. Create a feature branch from `main`.
2. Make and commit the application change.
3. Push the feature branch to GitHub.
4. Create a Pull Request with `main` as its base.
5. Add the `preview` label to the open PR.
6. From the repository root on branch `main`, run the single command:

   ```bash
   bash preview.sh
   ```

7. The script discovers eligible open PRs and selects the highest-numbered by default. To target a specific eligible PR, pass its number as the optional argument.
8. ApplicationSet polls GitHub and generates `demo-app-pr-<number>`; Argo CD displays that Application in its Applications dashboard and creates the `pr-<number>` namespace during sync.
9. The script waits for the Application/namespace, verifies the source SHA and replica count, waits for rollout, lists resources, starts port forwarding, and opens the matching dashboard page.

Because the checked-in ApplicationSet uses `targetRevision: main`, each generated Application uses the `main` revision and `deploy/staging` path. The PR label creates an isolated namespace/Application; it does not make the Application deploy the PR head branch.

## 6. Verification commands

Replace `123` with an eligible PR number. These commands are for manual inspection; no output is claimed as actual execution evidence.

```bash
git branch --show-current
gh auth status
gh api --paginate 'repos/sumanthcloudm-sudo/demo-app/pulls?state=open&per_page=100' --jq '.[] | select(any(.labels[]; .name == "preview")) | .number'
kubectl get applicationsets.argoproj.io demo-app-pr-previews -n argocd
kubectl get applications.argoproj.io -n argocd
kubectl get application demo-app-pr-123 -n argocd
kubectl get namespace pr-123
kubectl get deployment demo-app -n pr-123 -o wide
kubectl get pods -n pr-123 -o wide
kubectl rollout status deployment/demo-app -n pr-123 --timeout=300s
kubectl get application demo-app-pr-123 -n argocd -o jsonpath='sync={.status.sync.status} health={.status.health.status}{"\n"}'
```

The Git branch should be `main`; the GitHub query lists eligible PR numbers; the ApplicationSet and generated Application should appear in Argo CD; and the namespace, Deployment and pods should exist for the same PR number. Deployment replicas should match the script's eligible-PR count, pods should be Ready, and rollout status should complete. Successful Application status is `Synced` and `Healthy`.

**Illustrative output only — not actual results:**

~~~text
demo-app-pr-123   Synced   Healthy
NAME        READY   UP-TO-DATE   AVAILABLE
demo-app    2/2     2            2
~~~

The PR number and replica count are examples. Record real output from the target PC for manager review.

## 7. Troubleshooting

| Problem | First checks |
|---|---|
| PR is not discovered | Confirm the PR is open and has the exact `preview` label; allow the 60-second poll interval. |
| GitHub CLI authentication fails | Run `gh auth status`; sign in with `gh auth login` and confirm repository access. Check Git push credentials separately. |
| ApplicationSet does not discover PR | Inspect the ApplicationSet and its controller events; confirm repository owner/name, label filter, token Secret reference and GitHub connectivity. |
| PAT Secret missing or incorrect | Check metadata with `kubectl get secret github-pr-token -n argocd`; confirm key `token` and read access are configured. Never print Secret data. |
| Namespace missing | Inspect the generated Application and conditions; verify `CreateNamespace=true` and expected `pr-<number>` namespace. |
| Application not Synced/Healthy | Inspect `kubectl get application demo-app-pr-<number> -n argocd -o yaml`, the source revision/path, and preview namespace events. |
| Deployment or pods not ready | Use `kubectl describe deployment demo-app -n pr-<number>`, pod descriptions/logs, and namespace events to check scheduling and image pulls. |
| Port forwarding/dashboard fails | Check the `argocd-server` Service, local port availability, and port-forward log; the checked-in browser opener requires `powershell.exe`. |

The repository contains the ApplicationSet token reference, but no PAT value or Secret creation manifest. Expected outputs above are illustrative; verify an actual PR preview with live command output.

# Step 4: Test & Prepare Your Day 5 Demo

This step describes two manual tests of the checked-in PR preview configuration: create a preview by opening and labeling a Pull Request, then observe cleanup after closing that same Pull Request. The GitHub website actions and terminal verification commands are separate. These are procedures and expected outcomes only; this document does not record that either test has been run.

Before starting, confirm that the Step 3 ApplicationSet is installed in `argocd`, its referenced GitHub token Secret is available, and the Argo CD ApplicationSet controller is allowed to delete generated Applications. The manifest refers to Secret `github-pr-token`, key `token`; it does not contain the token value.

## Test 1: Create a Preview Environment

### A. Create and label the Pull Request in GitHub

First, use Git in a terminal to push the feature branch containing the change you want to demonstrate to GitHub. The following PR creation and labeling actions take place in the GitHub website:

1. Open the `demo-app` repository and select **Pull requests**, then **New pull request**.
2. Choose the feature branch as the compare branch and `main` as the base branch, then create the Pull Request.
3. A Pull Request (PR) asks for proposed branch changes to be reviewed and merged into a target branch. For this test, it gives the ApplicationSet an open GitHub PR to discover; creating the PR does not itself run a terminal command or create the Kubernetes preview resources.
4. In the PR page, add the exact label **`preview`**. Do not add a space or change its spelling. The ApplicationSet's GitHub Pull Request generator is configured with `labels: ["preview"]`, so it considers open PRs carrying that label eligible. An open PR without the label is not selected by this generator.

### B. Allow Argo CD to discover the PR

The manifest sets `requeueAfterSeconds: 60`, so the Pull Request generator checks GitHub again on an approximately 60-second interval. Allow at least one polling interval, and a little extra time for reconciliation and synchronization; creation is not necessarily immediate.

For a matching PR, the template names the generated Argo CD Application `demo-app-pr-<PR-number>` and sets its destination namespace to `pr-<PR-number>`. For example, PR 123 maps to Application `demo-app-pr-123` and namespace `pr-123`. `CreateNamespace=true` tells Argo CD to create the destination namespace as part of syncing the Application, so it does not need to exist beforehand. The manifest also gives Argo CD tracking metadata for the managed namespace.

**Source branch detail:** the checked-in ApplicationSet template uses `targetRevision: main`. It creates a separate Application and namespace for each eligible PR, but the current template points each generated Application at `main`; it does not select the PR's head branch. Keep this in mind when interpreting which code appears in the preview.

### C. Verify the generated Application and resources in a terminal

Run these read-only commands in a terminal configured for the intended Kubernetes cluster. Replace `123` below with the actual PR number. The value is only an example; do not type the angle-bracket form `<PR-number>` into a shell command.

```bash
PR_NUMBER=123
PREVIEW_NAMESPACE="pr-${PR_NUMBER}"
APP_NAME="demo-app-pr-${PR_NUMBER}"
```

These Bash assignments save the PR number and construct the names used by the following commands. Replace `123` with the number shown in the GitHub PR URL or title. In PowerShell, the equivalent assignments are `$PR_NUMBER = '123'; $PREVIEW_NAMESPACE = "pr-$PR_NUMBER"; $APP_NAME = "demo-app-pr-$PR_NUMBER"`.

```bash
kubectl get applications -n argocd
```

This lists Argo CD Applications in the `argocd` namespace. `get` reads resources, `applications` selects the Argo CD Application resource, and `-n argocd` selects its namespace. Look for `demo-app-pr-<your-number>`. The ApplicationSet itself may also be listed separately as an ApplicationSet resource; this command lists generated Applications.

```bash
kubectl get application "$APP_NAME" -n argocd
```

This reads the one generated Application for your PR. The name comes from the variable above; `-n argocd` is required because the Application object resides there. A row for the expected Application confirms it was created. Its `SYNC STATUS` and `HEALTH STATUS` should converge to `Synced` and `Healthy` when reconciliation succeeds.

```bash
kubectl get namespaces
```

This lists cluster namespaces. It has no `-n` option because namespaces are cluster-scoped. Look for `pr-<your-number>` to confirm the destination namespace was created.

```bash
kubectl get namespace "$PREVIEW_NAMESPACE"
```

This checks only the expected preview namespace. A namespace row means it exists; `STATUS` should normally become `Active` before workloads can run there.

```bash
kubectl get deployment demo-app -n "$PREVIEW_NAMESPACE" -o wide
```

This checks the `demo-app` Deployment in the PR namespace. The name matches the Deployment in the staging manifests. `-o wide` adds useful details such as the image and node. Wait for `READY` to match the desired replica count and `AVAILABLE` to show the available replicas. The replica count is controlled by the checked-in deployment and, when `preview.sh` is run, by that script's count of eligible open preview PRs; it is not necessarily one.

```bash
kubectl get pods -n "$PREVIEW_NAMESPACE" -o wide
```

This lists the preview namespace's Pods and adds node/IP details. `READY` should show all containers ready (for example, `1/1` per application pod) and `STATUS` should show `Running`. A Pod can appear before it is ready, so check `READY` as well as `STATUS`.

```bash
kubectl get all -n "$PREVIEW_NAMESPACE"
```

This provides a compact view of common workload and Service resources in the preview namespace. `all` does not include every Kubernetes resource kind, so use the specific Deployment and Pod commands above to verify readiness.

```bash
kubectl rollout status deployment/demo-app -n "$PREVIEW_NAMESPACE" --timeout=300s
```

This waits up to 300 seconds for the `demo-app` Deployment rollout. `deployment/demo-app` identifies the workload, `-n` selects the preview namespace, and `--timeout=300s` sets the maximum wait. A successful result reports that the rollout completed; a timeout means the Deployment did not become ready within that period and should be investigated.

**Expected example only — not actual test evidence:** for PR 123, the generated Application is named `demo-app-pr-123`, the namespace is `pr-123`, and a successfully ready Deployment might show `READY 2/2` with two running, ready Pods. The count is illustrative and depends on the current replica configuration and eligible PR count. Actual output may differ while resources are being created or synchronized.

## Test 2: Automatic Cleanup After Closing the Pull Request

### A. Close the same Pull Request in GitHub

In the GitHub website, reopen the same PR page and select **Close pull request**. Merging is not required for this cleanup test. Closing it changes its state from open to closed, so it no longer matches the Pull Request generator, which discovers open PRs with the `preview` label. Do not remove resources manually during this test.

The generator checks GitHub again at its configured approximately 60-second interval. After it observes the PR is closed, the desired generated-Application list no longer includes that PR. The ApplicationSet controller then removes the generated Application according to its deletion policy. The checked-in manifest does not set an ApplicationSet `spec.syncPolicy.applicationsSync` policy; Argo CD's default controller policy permits deletion, but a controller-wide policy override can change this behavior.

The generated Application template includes the `resources-finalizer.argocd.argoproj.io` finalizer. The ApplicationSet does not set `preserveResourcesOnDeletion: true`, so the normal cascading deletion behavior removes the Application's managed resources. The template also enables `CreateNamespace=true` and supplies managed namespace tracking metadata, including a tracking ID annotation, so the preview namespace is managed with the Application and is eligible for cleanup as well. Therefore, with the normal deletion policy and the checked-in tracking/finalizer configuration, the generated Application, its managed workload resources, and the preview namespace are expected to be deleted. Reconciliation and namespace finalizers can make this take additional time; do not treat the first poll as an instant deletion guarantee.

Argo CD documents these behaviors in [ApplicationSet deletion](https://argo-cd.readthedocs.io/en/release-3.4/operator-manual/applicationset/Application-Deletion/), [Application deletion](https://argo-cd.readthedocs.io/en/stable/user-guide/app_deletion/), and [namespace creation and tracking sync options](https://argo-cd.readthedocs.io/en/stable/user-guide/sync-options/). If the generated Application or namespace remains after allowing time for reconciliation, inspect the controller's deletion policy and the Application's finalizers before concluding cleanup failed.

### B. Verify cleanup from a terminal

Use the same PR number from Test 1. For example:

```bash
PR_NUMBER=123
PREVIEW_NAMESPACE="pr-${PR_NUMBER}"
APP_NAME="demo-app-pr-${PR_NUMBER}"
```

Replace `123` with the actual PR number. These assignments let the following read-only checks use the exact generated resource names.

```bash
kubectl get applications -n argocd
```

This lists the remaining Argo CD Applications. After reconciliation completes, the row for `demo-app-pr-<your-number>` should be absent; other PR Applications and the ApplicationSet are unaffected.

```bash
kubectl get application "$APP_NAME" -n argocd
```

This checks the specific generated Application. Once deleted, kubectl should report that the Application was not found. During cleanup it may still appear, possibly with a deletion timestamp while its finalizer completes.

```bash
kubectl get namespace "$PREVIEW_NAMESPACE"
```

This checks whether the PR namespace remains. After successful cleanup, kubectl should report that the namespace was not found. If it is still `Terminating`, cleanup has started but is not complete.

```bash
kubectl get pods -n "$PREVIEW_NAMESPACE"
```

This checks for remaining Pods in the preview namespace. If the namespace has already been deleted, kubectl reports that the namespace was not found. If the namespace still exists but contains no Pods, kubectl reports that no resources were found. Either can be consistent with cleanup; use the namespace check to confirm the namespace itself is gone.

A `NotFound` response means the Kubernetes API no longer has the named resource. For this test, that is the expected result after ApplicationSet reconciliation and cascading cleanup have finished. It is not evidence that the check itself failed. If the Application remains, the namespace is stuck terminating, or resources persist, inspect ApplicationSet controller policy, Application finalizers/conditions, and namespace events. **Do not run `kubectl delete namespace` as part of this test**: manual deletion would not demonstrate automatic cleanup.

## Day 5 Demo Checklist

Use this order for a clear demonstration:

1. Show `argocd/pr-previews.yaml`, highlighting the GitHub PR generator's exact `preview` label filter and 60-second polling interval.
2. In the GitHub website, create a PR targeting `main` and add the `preview` label.
3. Allow the polling/reconciliation interval, then show Argo CD discovering the PR and displaying its generated `demo-app-pr-<PR-number>` Application.
4. Show the matching `pr-<PR-number>` namespace, the `demo-app` Deployment, and its running, ready Pod or Pods.
5. Close the same PR in GitHub. Explain that merging is not needed for the cleanup test.
6. Allow another polling/reconciliation interval, then show that the generated Application and preview namespace have been removed automatically. Use the `NotFound` checks above to demonstrate completed cleanup; do not manually delete the namespace.

All sample names and outcomes in this section are illustrative. Capture actual output during the Day 5 demonstration; no test result is claimed here.
---

# Final POC 2 Submission and 10-Minute Demo Runbook

This section puts the repository tour, environment checks, and three live demonstrations in presentation order. It supplements the existing POC 2 Steps 1–4 above; it does not replace them. Commands and sample output below are instructions or illustrative examples, not evidence that a test was run.

## 1. Open the repository and find the POC 2 files

Start at the [demo-app GitHub repository](https://github.com/sumanthcloudm-sudo/demo-app). In the repository's **Code** tab, use the file list or search to open the paths below. Both checked-in Argo CD configurations watch branch `main`.

| Path in GitHub | What it contains and why it exists | Component that uses it | Show it in the demo? |
|---|---|---|---|
| `README.md` | Existing POC 1 guide for container build/signing and Kyverno admission verification. Keep this as the POC 1 entry point. | People following POC 1; its workflow/scripts are not the Argo CD sync controller. | Optional: show briefly to distinguish POCs; do not replace it. |
| `POC2-README.md` | Detailed POC 2 documentation: staging manifests, Argo CD setup/configuration, PR previews, tests, and this runbook. | Engineers and reviewers following POC 2. | Yes. |
| `deploy/staging/deployment.yaml` | Defines Deployment `demo-app`, four replicas in the checked-in file, RollingUpdate behavior, `app: demo-app` pod labels, a digest-pinned image, and container port 8080. It includes a `gitops-source-sha` Pod-template annotation used by `preview.sh`. | Argo CD reads desired state; the Kubernetes Deployment controller maintains Pods. | Yes: show replicas, image, labels, and the Pod template. |
| `deploy/staging/service.yaml` | Defines Service `demo-app` as `ClusterIP`, selecting `app: demo-app` Pods and forwarding port 8080 to named port `http`. It has no namespace field. | Argo CD applies it to the Application destination; Kubernetes networking routes traffic to selected Pods. | Optional. |
| `argocd/staging-application.yaml` | Defines Application `demo-app-staging`, watching this repository, branch `main`, path `deploy/staging`, destination namespace `staging`, with automated sync, prune, self-heal, and `CreateNamespace=true`. | Argo CD application controller. | Yes: essential to the staging demonstration. |
| `argocd/pr-previews.yaml` | Defines ApplicationSet `demo-app-pr-previews`: GitHub PR generator, exact label `preview`, 60-second poll; generated Applications are `demo-app-pr-<number>` and target namespace `pr-<number>`. Its source revision is `main`. | Argo CD ApplicationSet controller generates Applications; Argo CD syncs them. | Yes: essential to PR discovery and cleanup. Never show token contents; only a Secret reference is in this file. |
| `preview.sh` | Bash helper selecting an eligible open preview PR, changing the tracked staging replica count to the count of eligible PRs, possibly committing/pushing tracked changes to `main`, verifying the Application/namespace/SHA/replicas/rollout, then port-forwarding and opening the Application dashboard. | Bash, Git, GitHub CLI, kubectl, curl, Argo CD and the existing cluster. | Optional: explain its side effects; do not confuse it with PR creation or the ApplicationSet. |

The application source `src/main/java/com/demo/DemoApp.java` serves `Hello World!` on port 8080. POC 1's `Dockerfile`, `.github/workflows/build-and-sign.yml`, `policies/`, and `scripts/` support image building/signing/admission work. They are not the POC 2 GitOps controller. The existing GitHub Actions workflow runs on pushes to `main` to build and sign the image; it does not run `kubectl apply` for staging. No separate POC 2 deployment workflow appears in the repository inventory.

### POC 2 architecture in simple terms

~~~text
Staging:
Git commit pushed to main
  → Argo CD Application demo-app-staging watches deploy/staging
  → automatic sync applies desired YAML to namespace staging
  → Deployment demo-app maintains Pods; Service demo-app provides stable in-cluster access

PR preview:
Open GitHub PR + exact preview label
  → ApplicationSet polls GitHub
  → generated Application demo-app-pr-<number>
  → destination namespace pr-<number>
  → Deployment and Pods from the configured Git source
  → close PR; generator no longer includes it; Argo CD removes generated Application/resources
~~~

GitHub stores reviewed commits and Pull Requests. A **commit** records a change; pushing makes it available to Argo CD. A **Pull Request** proposes branch changes for review; the ApplicationSet uses PR state and labels to decide whether to generate an Application. **GitOps** means Git is the desired state and Argo CD continuously reconciles Kubernetes to it. An **Application** tells Argo CD which repository path/revision to sync and where to deploy. An **ApplicationSet** creates Applications from a template and a generator—in this case, eligible GitHub PRs.

The **staging namespace** is the shared target of `demo-app-staging`. Each eligible PR receives a separate **preview namespace**, `pr-<number>`. A Kubernetes **Deployment** maintains the requested replicas and replaces unhealthy/outdated Pods. A **Service** gives matching Pods a stable in-cluster endpoint. The `preview` **label** is the opt-in filter for ApplicationSet discovery. `CreateNamespace=true` allows Argo CD to create a destination namespace during sync. **Automated sync** applies Git changes without a manual Sync click. **Automatic cleanup** follows when a closed PR disappears from the generator's desired Application set and deletion/finalizer behavior permits removal.

**Important source behavior:** both checked-in Applications use `targetRevision: main`. The ApplicationSet creates a separate Application and namespace per eligible PR, but each generated Application currently reads `deploy/staging` from `main`, not the PR head branch. The PR test demonstrates discovery, Application generation, and namespace isolation; it does not deploy unique feature-branch code under this configuration.

## 2. Prepare the screen share and verify the existing environment

Before sharing your screen, open:

1. **Browser:** the repository link above, signed in to the GitHub account used for the demonstration.
2. **GitHub file tabs:** `POC2-README.md`, `deploy/staging/deployment.yaml`, `argocd/staging-application.yaml`, and `argocd/pr-previews.yaml`.
3. **Argo CD dashboard:** sign in with credentials already configured on your PC. If you access it through port-forwarding, start this in a terminal and keep that terminal open:

   ~~~bash
   kubectl port-forward -n argocd svc/argocd-server 8080:443
   ~~~

   This forwards local port 8080 to port 443 on the in-cluster Service. Open `https://localhost:8080` and use the credentials already provided for your installation. A certificate warning may appear for the local endpoint. Do not display passwords or tokens.
4. **Terminal:** use PowerShell for the portable kubectl checks below. Use Git Bash when running `preview.sh`. Open the terminal in your local `demo-app` repository.
5. **Kubernetes context:** select and verify the existing POC cluster. Do not create another cluster.

Check that tools are available; skip installation for tools that already work:

~~~powershell
git --version
docker --version
docker info
kind version
kubectl version --client
gh --version
bash --version
curl --version
~~~

The version commands print installed client/tool versions. `docker info` contacts Docker Engine/Desktop and should include server information; a client version alone does not prove Docker is running. Version strings vary by machine. **Illustrative only:** `git version ...`, `Docker version ...`, `kind v...`, and `Client Version: v...` are output shapes, not versions recorded for this POC. If a command is unavailable, use the Step 2 installation instructions only for that missing tool.

Check the existing cluster and select its context:

~~~powershell
docker info
kind get clusters
kubectl config get-contexts
kubectl config current-context
kubectl config use-context kind-signing-demo
kubectl config current-context
kubectl get nodes -o wide
kubectl cluster-info
~~~

- `docker info` confirms the engine used by kind responds. If it fails, start Docker Desktop/Engine.
- `kind get clusters` lists existing kind clusters; expect `signing-demo`. If missing, check Docker/account/context rather than creating another cluster.
- `kubectl config get-contexts` lists kubeconfig contexts; confirm `kind-signing-demo` exists.
- `kubectl config current-context` prints the currently selected context.
- `kubectl config use-context kind-signing-demo` selects the existing cluster in local kubeconfig; it does not create a cluster or deploy resources.
- Run `kubectl config current-context` again to confirm selection.
- `kubectl get nodes -o wide` checks node readiness/details; the kind control-plane node should show `Ready`.
- `kubectl cluster-info` checks API-server connectivity and prints cluster endpoints.

**Expected output example only — not actual evidence:** `kind get clusters` includes `signing-demo`, the current context is `kind-signing-demo`, and a row from `kubectl get nodes` has `STATUS Ready`. No live cluster result is asserted here.

Check GitHub CLI authentication if using `preview.sh`:

~~~bash
gh auth status
git remote -v
git branch --show-current
git status --short
~~~

`gh auth status` confirms the GitHub CLI identity used by the script's PR query. `git remote -v` shows fetch/push destinations; confirm `origin` is the intended repository. `git branch --show-current` prints the current branch. `git status --short` reveals local changes. The script requires `main` and runs `git add -u`; commit or set aside unrelated tracked changes before running it because it may stage and push those changes too. Never expose credential values.


## 3. Demo Test 1 — a Git commit automatically syncs to staging

### A. Show the source files in GitHub

1. In the repository's **Code** tab, open deploy/staging/deployment.yaml.
2. Point out kind: Deployment, metadata.name: demo-app, spec.replicas: 4, the app: demo-app selector/Pod label, digest-pinned image, and container port 8080. Four is the current checked-in value.
3. Open argocd/staging-application.yaml. Point out Application demo-app-staging; repository, targetRevision main, path deploy/staging; destination namespace staging; automated sync, prune, self-heal, and CreateNamespace=true.
4. The Deployment manifest does not set a namespace; the Application supplies staging as its destination.

### B. Make a safe demonstration change

Use a top-level Deployment metadata annotation as a visible, nonfunctional change. Put it under Deployment metadata alongside name, not under spec.template.metadata. It does not change the Pod template or request a rollout. Do not change replicas, image digest, application code, container port, or the gitops-source-sha Pod-template annotation. The preview script checks that source-SHA annotation.

For example, add this entry under the existing Deployment metadata:

~~~yaml
metadata:
  name: demo-app
  annotations:
    demo.poc2/last-demo-change: "day5-auto-sync"
~~~

Preserve the rest of the manifest and indentation; this snippet shows the insertion point, not a replacement file. If this annotation already exists, change its value. This gives Argo CD a Git change to sync without changing application behavior or restarting Pods.

### C. Commit and push to the branch Argo CD watches

Use Git Bash or PowerShell at the repository root. Check the current state:

~~~bash
git branch --show-current
git status --short
~~~

The first command prints the current branch; the second lists pending changes. If there are unrelated changes, stop and keep them out of the demo commit. The staging Application watches main.

If the worktree is clean and you are not already on up-to-date main, select/update it before editing:

~~~bash
git switch main
git pull --ff-only origin main
git branch --show-current
git status --short
~~~

git switch main selects the watched branch. git pull --ff-only origin main fetches and fast-forwards from GitHub without creating a merge commit. The final checks confirm the selected branch and worktree again. If main is protected, submit a PR and merge it before expecting Argo CD to sync the change.

After saving the annotation in deploy/staging/deployment.yaml, run:

~~~bash
git diff --check
git diff -- deploy/staging/deployment.yaml
git add deploy/staging/deployment.yaml
git commit -m "Demo staging Argo CD auto-sync"
git push origin main
~~~

git diff --check checks whitespace. git diff displays the change for review. git add stages only the Deployment manifest. git commit records it. git push origin main publishes the commit to the branch configured in the Application; it requires permission to push.

The POC 1 GitHub Actions workflow also runs on pushes to main to build/sign an image. That is a separate CI action. Argo CD deploys staging; the workflow does not run kubectl apply for this Application.

### D. Show sync in Argo CD and verify Kubernetes

In the Argo CD dashboard, open **Applications** → **demo-app-staging**. Point out the Git source/revision, changed desired state/diff, and sync/health status. Automated sync may take time after the commit reaches GitHub. Wait for Synced; Healthy means Argo CD reports managed resources healthy. Claim success only if the live status shows it.

~~~bash
kubectl get application demo-app-staging -n argocd
~~~

This reads the Application object in namespace argocd. Check SYNC STATUS and HEALTH STATUS; settled states are expected to be Synced and Healthy.

~~~bash
kubectl get deployment demo-app -n staging -o wide
~~~

This reads the staging Deployment and adds image/node details. READY should match the desired replica count, currently four in the checked-in file, once available.

~~~bash
kubectl get pods -n staging -o wide
~~~

This lists Pods in staging. Check STATUS Running and all containers ready (for example, 1/1 per Pod). The top-level annotation does not change the Pod template, so no Pod replacement is expected from this particular edit.

~~~bash
kubectl get service demo-app -n staging
~~~

This verifies the demo-app Service exists in staging; its declared Service port is 8080.

**Illustrative output only — not actual test evidence:** Application Synced/Healthy, Deployment READY 4/4, and Pods Running/1/1 are possible successful states. Confirm actual values during the demo.

After the demo, remove the temporary annotation through a reviewed Git change and push/merge it to main if the repository should return to its previous manifest state. That cleanup commit should also sync through Argo CD.

## 4. Demo Test 2 — create a PR preview

### A. Prepare a feature branch with a real PR diff

The generator needs an open PR. If you do not already have a branch with a commit, create a documentation-only demo change; no image/application change is needed because the current ApplicationSet reads main:

~~~bash
git switch main
git pull --ff-only origin main
git switch -c demo/pr-preview-day5
~~~

git switch main selects the base branch. git pull --ff-only origin main updates without creating a merge commit and stops if fast-forwarding is not possible. git switch -c creates and selects the demo branch. Choose another unused branch name if this one already exists.

Make a harmless documentation edit in POC2-README.md, save it, then run:

~~~bash
git diff --check
git add POC2-README.md
git commit -m "Prepare PR preview demo"
git push -u origin demo/pr-preview-day5
~~~

These commands check whitespace, stage the documentation edit, commit it, and publish the branch while setting its upstream. Replace the branch name if you chose another. This pushes a branch; it does not create a PR.

### B. Create and label the PR in GitHub

In GitHub, open **Pull requests** → **New pull request**. Choose demo/pr-preview-day5 (or your branch) as the compare/head branch and main as the base. Create the PR, then add the exact preview label in its **Labels** section. If that label does not exist, create it first if you have permission. A PR proposes changes for review/merge; here its open state and label also provide metadata for ApplicationSet discovery. Creating a PR does not apply Kubernetes YAML.

The ApplicationSet checks open PRs with preview in the configured repository using Secret reference github-pr-token, key token, in namespace argocd. Its polling interval is 60 seconds. Allow a polling cycle plus reconciliation; discovery is not immediate.

For PR 123, the generated Application is demo-app-pr-123 and the destination namespace is pr-123. CreateNamespace=true lets Argo CD create that namespace during sync. The source remains main and deploy/staging, so a separate namespace does not mean the PR head branch is deployed.

### C. Verify the Application and preview namespace

Replace 123 with the number in the PR URL. These Bash variables construct the names:

~~~bash
PR_NUMBER=123
PREVIEW_NAMESPACE="pr-$PR_NUMBER"
APP_NAME="demo-app-pr-$PR_NUMBER"
~~~

In PowerShell, the equivalent assignments are: $PR_NUMBER = '123'; $PREVIEW_NAMESPACE = "pr-$PR_NUMBER"; $APP_NAME = "demo-app-pr-$PR_NUMBER".

In Argo CD, open **Applications** and select demo-app-pr-<PR-number>. Confirm its destination namespace and sync/health status. Then run:

~~~bash
kubectl get application "$APP_NAME" -n argocd
~~~

This checks the generated Application. A row confirms it exists; wait for Synced/Healthy before describing it as settled.

~~~bash
kubectl get namespace "$PREVIEW_NAMESPACE"
~~~

This checks the PR-number namespace. Active is the expected state while it is in use.

~~~bash
kubectl get deployment demo-app -n "$PREVIEW_NAMESPACE" -o wide
~~~

This checks Deployment demo-app in the isolated namespace. Wait for its available/ready count to meet the desired replicas.

~~~bash
kubectl get pods -n "$PREVIEW_NAMESPACE" -o wide
~~~

This lists preview Pods. Check STATUS Running and all containers ready; a Pod can appear before it is ready.

~~~bash
kubectl rollout status deployment/demo-app -n "$PREVIEW_NAMESPACE" --timeout=300s
~~~

This waits up to five minutes for the Deployment rollout. Completion means Kubernetes reports rollout complete. A timeout means inspect Deployment/Pod events instead of claiming success.

Expected names are demo-app-pr-<number> and pr-<number>. Any status or replica examples are illustrative; capture actual output during the demo.

### D. Explain the preview.sh script separately

The script is at the repository root. It is a Bash helper, not the PR creation mechanism and not the ApplicationSet. Create/label the PR in GitHub; ApplicationSet discovers it. Run the script from Git Bash at the repository root:

~~~bash
bash preview.sh
~~~

Without an argument, it selects the highest-numbered eligible open PR. To request one specific eligible PR:

~~~bash
bash preview.sh 123
~~~

Replace 123 with an open PR number carrying preview. Before running, confirm branch main, successful gh auth status, context kind-signing-demo, and no unrelated tracked changes from git status --short.

The script pulls origin main, queries GitHub CLI for open labeled PRs, counts them, changes replicas in deploy/staging/deployment.yaml to the eligible PR count, stages tracked changes with git add -u, commits if there are staged changes, and pushes to origin main. It then finds the source commit, waits for the Application and namespace, requests Argo CD refreshes, checks source SHA and replica count, waits for deployment/demo-app rollout, and lists namespace resources. Finally, it port-forwards argocd-server, detects a local port, checks it with curl, opens the selected Application page using powershell.exe, and cleans up port-forwarding on exit.

**Review side effects before running:** the script can commit/push to shared main; git add -u can include every modified tracked file. Its replica edit can sync to staging and generated Applications because they read the same path on main. The browser opener uses powershell.exe, so the checked-in script is oriented to compatible Bash with that command available. Running it is optional for ApplicationSet generation and is an additional automation demonstration with real Git effects.

## 5. Demo Test 3 — close the PR and verify automatic cleanup

In GitHub, reopen the same preview PR and select **Close pull request**. Merging is not necessary. Do not delete the namespace manually. Closing the PR means it no longer matches the open-PR generator; after the next approximately 60-second poll and reconciliation, the ApplicationSet should remove its generated Application.

The generated Application template has finalizer resources-finalizer.argocd.argoproj.io; the ApplicationSet does not set preserveResourcesOnDeletion: true; and the namespace has Argo CD tracking metadata. Under normal ApplicationSet deletion policy, deleting the generated Application cascades to managed resources and the tracked namespace. The manifest does not set spec.syncPolicy.applicationsSync; a controller-wide policy override can restrict deletion. Allow time for finalizers and namespace cleanup; do not promise instant deletion.

Use the same PR number and variables from Test 2:

~~~bash
kubectl get applications -n argocd
~~~

This lists remaining Applications. After reconciliation, demo-app-pr-<number> should be absent; other preview Applications and the ApplicationSet remain.

~~~bash
kubectl get application "$APP_NAME" -n argocd
~~~

This checks the specific generated Application. NotFound after reconciliation means the Application object was removed. It may still exist while its finalizer completes.

~~~bash
kubectl get namespace "$PREVIEW_NAMESPACE"
~~~

This checks the namespace itself. NotFound means the Kubernetes API no longer has it and is the expected completed-cleanup result. Terminating means deletion started but is not complete.

~~~bash
kubectl get pods -n "$PREVIEW_NAMESPACE"
~~~

This checks for remaining Pods. If the namespace is gone, kubectl reports namespace not found; if it exists but has no Pods, kubectl reports no resources. Use the namespace command to prove namespace deletion.

If the Application remains after reconciliation or the namespace remains stuck, inspect ApplicationSet controller deletion policy, generated Application finalizers/conditions, and namespace events. Do not run kubectl delete namespace in this test: manual deletion does not demonstrate automatic cleanup.

## 6. Exact 10-minute screen-share schedule

| Time | Navigate/show | Command/action | Point out | Suggested presenter sentence |
|---|---|---|---|---|
| 0–1 min | Repository and architecture diagram in this README. | kubectl config current-context | Context should be kind-signing-demo; explain GitOps and staging versus preview. | “Git is the desired state, and Argo CD continuously reconciles the cluster to it.” |
| 1–2 min | Show deployment.yaml, staging-application.yaml, then pr-previews.yaml. | kubectl get application demo-app-staging -n argocd | Deployment config, watched main path, auto-sync, label filter, and per-PR names. | “The staging Application watches main; the ApplicationSet creates an Application and namespace for each open PR labeled preview.” |
| 2–5 min | Make the metadata-only change, show its commit in GitHub, then open demo-app-staging in Argo CD. | Test 1 Git commands, then kubectl get deployment demo-app -n staging -o wide and kubectl get pods -n staging -o wide. | Push reaches watched branch; show Synced/Healthy and ready Pods only if observed. | “This commit changes declared Git state; Argo CD detects and syncs it to staging without direct kubectl apply.” |
| 5–8 min | Create feature PR targeting main, add preview, and show generated Application. | kubectl get application "$APP_NAME" -n argocd; kubectl get namespace "$PREVIEW_NAMESPACE"; kubectl get pods -n "$PREVIEW_NAMESPACE" -o wide. | Wait for polling/reconciliation; show names/readiness. | “The exact label opts this open PR into discovery, giving it a separate namespace.” |
| 8–9 min | Close the same PR; show Application and namespace checks. | kubectl get application "$APP_NAME" -n argocd; kubectl get namespace "$PREVIEW_NAMESPACE". | Allow finalizers; show NotFound only if observed. Never manually delete. | “After closing, the PR leaves the generator's desired set, allowing Argo CD to remove its Application and tracked resources.” |
| 9–10 min | Return to README and summarize actual observations. | No new command required. | Separate evidence from examples; mention previews source from main. | “The demo showed staging reconciliation and the PR namespace lifecycle; this template reads manifests from main for every preview.” |

Commands in the table are shorthand for the full blocks above. Use the complete blocks and explanations when rehearsing. If reconciliation takes longer than the time slot, explain what is pending; do not present expected outcomes as observed.

## 7. Final submission checklist and README files

The repository already contains a detailed POC 2 guide, POC2-README.md. Root README.md is an existing, substantial POC 1 guide with its own setup/demo commands; retain it and do not overwrite it. The repository inventory does not show a separate short POC 2 quick-start README.

Submit:

1. **Updated repository:** [demo-app on GitHub](https://github.com/sumanthcloudm-sudo/demo-app).
2. **POC 2 documentation:** submit/link POC2-README.md as the detailed implementation/demo guide. If the reviewer explicitly requires a short setup-only README, create a separate POC2-QUICKSTART.md or POC2-SUBMISSION-README.md linking to the detailed guide; keep root README.md dedicated to POC 1.
3. **Screen-share demo:** show staging commit sync, PR label discovery/preview namespace, and PR-close cleanup with actual live output.

Before presenting, confirm tool access/current context, dashboard login, a safe staging metadata-only change, feature branch with a real diff, and that the preview Secret/controller deletion policy are configured on the target cluster. Repository files do not prove these runtime conditions. Record actual sync, health, readiness, and cleanup results during the demo; illustrative examples are not test evidence.


## POC 2 Submission Links and Concise Setup Checklist

### Deliverable 1: Repository and implementation links

Repository: [https://github.com/sumanthcloudm-sudo/demo-app](https://github.com/sumanthcloudm-sudo/demo-app)

From GitHub's **Code** tab on branch main, open these POC 2 implementation paths:

| Path | Direct GitHub link | Purpose |
|---|---|---|
| deploy/staging/ | [Staging folder](https://github.com/sumanthcloudm-sudo/demo-app/tree/main/deploy/staging) | Contains the Deployment and Service desired-state manifests Argo CD syncs. |
| deploy/staging/deployment.yaml | [Deployment manifest](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/deploy/staging/deployment.yaml) | Declares the demo-app workload, replicas, image, selectors, and container port. |
| deploy/staging/service.yaml | [Service manifest](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/deploy/staging/service.yaml) | Declares in-cluster Service demo-app and its port/pod selector. |
| argocd/staging-application.yaml | [Staging Application](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/argocd/staging-application.yaml) | Tells Argo CD to watch main/deploy/staging and sync to namespace staging. |
| argocd/pr-previews.yaml | [PR ApplicationSet](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/argocd/pr-previews.yaml) | Discovers open PRs labeled preview and generates one Argo CD Application/namespace per PR. |
| preview.sh | [Preview helper](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/preview.sh) | Selects an eligible PR, checks the preview, and opens its Argo CD dashboard page; it can also commit and push tracked changes to main. |

### Deliverable 2: Short setup and verification commands

The software installation and setup on the owner's computer are already complete. Any installation commands below are reproduction instructions for a new user, not pending tasks on that computer. The remaining commands are checks a user can run to verify their own setup; this README does not claim that those commands or tests were executed. Run terminal commands from the repository root. The kubectl commands are portable across PowerShell, Bash, and Zsh unless a shell is called out.

#### 1. Check prerequisites and versions

~~~text
git --version
docker --version
docker info
kind version
kubectl version --client
gh --version
bash --version
curl --version
~~~

git --version, docker --version, kind version, kubectl version --client, gh --version, bash --version, and curl --version print the named tools' installed versions. docker info contacts the daemon and confirms Docker is running. GitHub CLI, Bash, and curl are needed for preview.sh; the other tools support the existing cluster and Kubernetes checks. If a tool is already installed, do not reinstall it.

#### 2. Verify the existing kind cluster and Kubernetes context

~~~text
kind get clusters
kubectl config get-contexts
kubectl config current-context
kubectl config use-context kind-signing-demo
kubectl config current-context
kubectl get nodes -o wide
kubectl cluster-info
~~~

kind get clusters lists local kind clusters and should include signing-demo. kubectl config get-contexts lists kubeconfig contexts. The first kubectl config current-context prints the current selection; kubectl config use-context kind-signing-demo selects the existing cluster without creating it; the next current-context confirms selection. kubectl get nodes -o wide checks that the node is Ready, and kubectl cluster-info confirms API connectivity. Do not run kind create cluster for this POC.

#### 3. Install Argo CD only if it is not already installed; then verify it

The detailed Step 2 installation procedure above is the reproduction guide. If Argo CD is not present and the existing context is confirmed, these are the namespace/install commands from that procedure. Skip them if Argo CD is already installed:

~~~text
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side --force-conflicts -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl wait --for=condition=Available deployment --all -n argocd --timeout=5m
~~~

The first command creates the argocd namespace if needed; dry-run produces YAML and apply -f - submits it from standard input, so it is repeatable. The second applies the official stable Argo CD manifest to argocd; server-side apply manages fields at the API server, and force-conflicts takes ownership of conflicting fields, so use it only for this intentional install/reproduction procedure. The stable URL can change upstream over time; pin a reviewed release for repeatable production setup. The third waits up to five minutes for Argo CD Deployments to become Available.

Verify the existing installation:

~~~text
kubectl get namespace argocd
kubectl get deployments -n argocd
kubectl get pods -n argocd -o wide
kubectl get services -n argocd
kubectl get deployment argocd-server -n argocd -o jsonpath='{.spec.template.spec.containers[0].image}'
~~~

kubectl get namespace argocd checks that the namespace exists; get deployments checks Argo CD Deployment availability; get pods checks component readiness/status; get services lists in-cluster endpoints; the jsonpath command prints the argocd-server image reference. Its tag or digest is version evidence for that installation; record the actual value. No version or successful result is asserted by this guide.

#### 4. Open the Argo CD dashboard

~~~text
kubectl port-forward -n argocd svc/argocd-server 8080:443
~~~

This forwards local port 8080 to the Argo CD server Service on port 443. Keep the command running in its own terminal and open https://localhost:8080 in a browser. Sign in using credentials already configured for the installation; credentials are not stored in this repository and must not be exposed in the demo.

#### 5. Apply or verify the staging Application

Only apply after Argo CD is installed and the correct context is selected:

~~~text
kubectl apply -f argocd/staging-application.yaml
kubectl get application demo-app-staging -n argocd
~~~

The apply command creates or updates the checked-in Application declaration. The get command reads that object and reports sync/health status. Its source is main/deploy/staging and destination is staging.

#### 6. Apply or verify the PR ApplicationSet

Only apply after the ApplicationSet CRD is available and its GitHub token Secret is configured:

~~~text
kubectl apply -f argocd/pr-previews.yaml
kubectl get applicationsets.argoproj.io demo-app-pr-previews -n argocd
~~~

The apply command creates or updates the PR generator declaration. The get command verifies that ApplicationSet demo-app-pr-previews exists in argocd. Its polling interval is 60 seconds and label filter is preview.

#### 7. Verify the GitHub PR access Secret requirement

~~~text
kubectl get secret github-pr-token -n argocd
kubectl get secret github-pr-token -n argocd -o go-template='{{if .data.token}}key token: present{{else}}key token: missing{{end}}'
~~~

The first command checks that the Secret object exists. The second reports whether key token exists without printing its encoded value. The ApplicationSet references this Secret name/key to read GitHub PR metadata; provision a GitHub token with the required read-only repository/PR access through an approved secure process. The repository contains no Secret manifest or PAT value. Never use commands that print Secret data or commit a token.

#### 8. Verify staging Deployment, Service, and Pods

~~~text
kubectl get deployment demo-app -n staging -o wide
kubectl get service demo-app -n staging
kubectl get pods -n staging -o wide
~~~

The first command inspects the Deployment, image, and replica readiness; the second checks the Service and port; the third lists Pod status/readiness. Compare live state with deploy/staging/deployment.yaml and service.yaml. Treat status as unverified until checked on the target PC.

#### 9. Verify a preview Application and namespace

After opening a GitHub PR and adding the exact preview label, replace 123 with its actual PR number:

~~~text
kubectl get application demo-app-pr-123 -n argocd
kubectl get namespace pr-123
kubectl get deployment demo-app -n pr-123 -o wide
kubectl get pods -n pr-123 -o wide
~~~

In order, these commands check the generated Application, PR-specific namespace, Deployment, and Pods. Names come from argocd/pr-previews.yaml. Wait for sync/health and workload readiness; 123 is a placeholder, not evidence.

#### 10. Verify automatic cleanup after closing the PR

Close the same PR in GitHub; do not merge or manually delete its namespace for this test. After ApplicationSet polling and Argo CD reconciliation, check:

~~~text
kubectl get application demo-app-pr-123 -n argocd
kubectl get namespace pr-123
kubectl get pods -n pr-123
~~~

Replace 123 with the actual PR number. In order, these read the generated Application, namespace, and Pods. Once cleanup is complete, the Application and namespace checks should return NotFound; if the namespace is gone, the Pod check reports that the namespace was not found. NotFound means Kubernetes no longer has the named resource. The manifest has a generated-Application resources finalizer and namespace tracking metadata, but a controller-wide deletion policy can affect behavior; allow time for cleanup and inspect controller policy if resources remain.
