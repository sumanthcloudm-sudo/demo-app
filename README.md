# DevOps POC 1: Container Signing and Automated Deployment Gate

This README follows the implementation steps in the order they are provided.

## Repository structure

The main files and folders used by this POC are:

| File or folder | Purpose |
|---|---|
| [`Dockerfile`](Dockerfile) | Defines how Docker builds and runs the sample Java application. |
| [`src/`](src/) | Contains the Java application source code. |
| [`pom.xml`](pom.xml) | Maven project configuration. |
| [`.github/`](.github/) | GitHub Actions workflow configuration, including the image build and signing workflow. |
| [`deploy/`](deploy/) | Kubernetes deployment and service manifests. |
| [`policies/`](policies/) | Kyverno policy definitions used by the POC. |
| [`argocd/`](argocd/) | Argo CD configuration files. |

### Dockerfile

Open the [Dockerfile](Dockerfile) in the repository to view the source file. Its current contents are shown below:

```dockerfile
FROM eclipse-temurin:21-jdk AS build
WORKDIR /app
COPY src/main/java ./src/main/java
RUN mkdir -p classes && javac -d classes src/main/java/com/demo/DemoApp.java

FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=build /app/classes ./classes
EXPOSE 8080
CMD ["java", "-cp", "classes", "com.demo.DemoApp"]
```

**What this Dockerfile does:**

1. Uses Eclipse Temurin Java 21 JDK as the build stage.
2. Copies the Java source code into the build image.
3. Compiles `DemoApp.java` into Java class files.
4. Uses the smaller Eclipse Temurin Java 21 JRE image for the runtime stage.
5. Copies the compiled classes into the runtime image.
6. Exposes application port `8080` and starts `com.demo.DemoApp`.

## Step 1 – Build and push the unsigned Java application image

### What this step does

The Java sample application and its `Dockerfile` are already present in this repository. In this step, you will build the application image on your laptop and push it directly to GitHub Container Registry (GHCR) with the tag `unsigned`.

The image name used by this POC is:

```text
ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

This is the **unsigned image**. It is intentionally pushed directly from the developer's laptop; it is not signed by the GitHub Actions workflow.

### 1.1 Prerequisites

Install these tools before continuing:

| Software | Why it is required | Version check |
|---|---|---|
| Git | Downloads the sample repository and source code. | `git --version` |
| Docker Desktop (Windows/macOS) or Docker Engine (Linux) | Builds the container image and pushes it to GHCR. | `docker --version` |
| Docker Buildx | Provides Docker's image build functionality. It is included with current Docker Desktop installations. | `docker buildx version` |
| GitHub account with access to this repository | Allows you to create a registry token and push the image. | Sign in at [GitHub](https://github.com/) |

**Java and Maven are not required on the laptop for this image-build step.** The repository's Dockerfile uses the Eclipse Temurin Java 21 build image to compile the Java source inside Docker. The Dockerfile and application source are already in the repository.

### 1.2 Install the required software

Choose the instructions for your operating system.

#### Windows 10/11

Open **PowerShell as a normal user** and install Git:

```powershell
winget install --id Git.Git -e
```

Install Docker Desktop:

```powershell
winget install --id Docker.DockerDesktop -e
```

After installation, start Docker Desktop and wait until it reports that Docker is running. If Windows asks you to sign out or restart, do so.

Open a new **Git Bash** terminal for the remaining commands in this README.

#### Ubuntu Linux

Update the package list:

```bash
sudo apt update
```

Install Git and the tools needed to add Docker's official package repository:

```bash
sudo apt install -y git ca-certificates curl
```

Install Docker Engine by following Docker's official Ubuntu instructions:

[Install Docker Engine on Ubuntu](https://docs.docker.com/engine/install/ubuntu/)

After installation, start and enable Docker:

```bash
sudo systemctl enable --now docker
```

If your Linux account is not configured for Docker access, use the approved administrator method for your machine. Do not assume that Docker commands work without `sudo`.

#### macOS

Install Homebrew if it is not already installed:

[Homebrew installation instructions](https://brew.sh/)

Install Git:

```bash
brew install git
```

Install Docker Desktop:

```bash
brew install --cask docker
```

Start Docker Desktop from Applications and wait until Docker reports that it is running.

### 1.3 Verify the installations

Run each command separately in Git Bash, Ubuntu Bash, or macOS Terminal.

Check Git:

```bash
git --version
```

Check Docker CLI:

```bash
docker --version
```

Check Docker Buildx:

```bash
docker buildx version
```

Check that the Docker engine is running and reachable:

```bash
docker info
```

**Expected result:** Each version command displays an installed version. `docker info` displays Docker Engine details without a connection error. If it reports that it cannot connect to the Docker daemon, start Docker Desktop (Windows/macOS) or start Docker Engine (Linux) before continuing.

### 1.4 Clone the repository

If you do not already have the repository on your laptop, clone it:

```bash
git clone https://github.com/sumanthcloudm-sudo/demo-app.git
```

Move into the repository directory:

```bash
cd demo-app
```

If you already cloned the repository, open Git Bash or a terminal in that existing repository folder instead. Do not clone it again.

Confirm that you are in the correct repository:

```bash
git remote -v
```

The output should include `https://github.com/sumanthcloudm-sudo/demo-app.git`.

### 1.5 Build the unsigned image on your laptop

Make sure the terminal is at the repository root (the folder containing the `Dockerfile`).

Build the image and apply the required unsigned tag:

```bash
docker build -t ghcr.io/sumanthcloudm-sudo/demo-app:unsigned .
```

The Dockerfile uses Java 21 build/runtime images and exposes application port `8080`.

Check that the image was created:

```bash
docker image ls ghcr.io/sumanthcloudm-sudo/demo-app
```

**Expected result:** The image list contains the `unsigned` tag.

### 1.6 Authenticate Docker to GHCR

A developer pushing an image from a laptop must authenticate to GitHub Container Registry first. The GitHub Actions workflow uses `GITHUB_TOKEN`, but that token is available only inside the workflow; it is not automatically available to Docker on your laptop.

1. Open [GitHub personal access tokens (classic)](https://github.com/settings/tokens).
2. Generate a token (classic) with the `write:packages` scope. If the package is private and you also need to pull it, include `read:packages`.
3. Make sure your GitHub account has permission to publish to the `sumanthcloudm-sudo/demo-app` GHCR package.
4. In Git Bash, enter your GitHub username and paste the token when prompted. The token is read without displaying it:

```bash
read -rp "GitHub username: " GH_USERNAME
read -rsp "GitHub PAT (classic): " CR_PAT
echo
printf '%s' "$CR_PAT" | docker login ghcr.io -u "$GH_USERNAME" --password-stdin
unset CR_PAT
```

**Expected result:** Docker displays `Login Succeeded`.

Never paste your token into the README, source code, screenshots, or a Git commit. Do not share it with another developer.

**Permission note:** Cloning a public repository does not give you permission to push images to its GHCR package. If you do not have package write access, ask the repository/package owner to grant it, or use your own fork and GHCR namespace. For your own fork, update the image namespace consistently in the Docker build/push commands, GitHub Actions workflow, Kyverno policy image references, and trusted workflow subject before running the tests.

### 1.7 Push the unsigned image to GHCR

Push the image from your laptop:

```bash
docker push ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

**Expected result:** Docker completes the upload and reports the pushed image reference.

You can check the package in GitHub under the account's **Packages** section. If the package is private, users and automation that need to pull it must have the appropriate package access.

### 1.8 Confirm the image is available in the registry

Check the image reference locally:

```bash
docker image inspect ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

The image has now been built and pushed with the `unsigned` tag. Do not treat a successful push as proof that the image is signed. The purpose of the later admission-policy test is to demonstrate that Kubernetes rejects this unsigned image.

**Step 1 complete:** The Java sample application image has been built on the laptop and pushed to GHCR as `ghcr.io/sumanthcloudm-sudo/demo-app:unsigned`.

---

## Step 2 – Set up automated image signing with GitHub Actions

### What this step does

In this step, GitHub Actions builds the Java application image whenever code is pushed to the `main` branch. It pushes the image to GitHub Container Registry (GHCR), signs the image using **Cosign**, and verifies the signature.

The workflow uses GitHub Actions' built-in `GITHUB_TOKEN` to authenticate to GHCR and GitHub's OIDC identity to obtain the signing certificate. You do not need to create or store a Cosign private key or a long-lived registry password.

The workflow file is:

[`.github/workflows/build-and-sign.yml`](.github/workflows/build-and-sign.yml)

### 2.1 Understand the workflow

The workflow performs these operations:

1. Starts on a push to the `main` branch. It can also be started manually using **workflow_dispatch**.
2. Checks out the repository source code.
3. Sets up Docker Buildx.
4. Logs in to GHCR using the automatically provided `GITHUB_TOKEN`.
5. Installs Cosign in the GitHub-hosted runner.
6. Builds the Docker image and pushes two tags:
   - `ghcr.io/sumanthcloudm-sudo/demo-app:signed`
   - `ghcr.io/sumanthcloudm-sudo/demo-app:<commit-sha>`
7. Signs the pushed image by its immutable digest using Cosign and GitHub Actions OIDC. Signing the digest ensures the signature identifies the exact image content, rather than relying only on a tag that can move.
8. Verifies the signature and checks that the certificate identity belongs to this repository's `main` branch workflow.
9. Updates `deploy/staging/deployment.yaml` to use the signed image digest, then commits and pushes that GitOps change to `main`.

**Important:** The workflow installs Cosign before the build step so that Cosign is ready when the signing step runs. The workflow also includes signature verification and a GitOps deployment-file update in addition to the three core actions in this step.

### 2.2 GitHub Actions permissions

The workflow declares these permissions:

| Permission | Why it is required |
|---|---|
| `contents: write` | Allows the workflow to commit the updated staging deployment manifest to the repository. |
| `packages: write` | Allows the workflow to push the image to GHCR. |
| `id-token: write` | Allows Cosign to request a GitHub OIDC token for keyless signing. |

These permissions are declared in the workflow file. Do not replace OIDC signing with a stored Cosign private key.

### 2.3 Review the workflow file

Open the [`build-and-sign.yml` workflow on GitHub](.github/workflows/build-and-sign.yml). The complete current workflow is shown below:

```yaml
name: Build Sign and Verify Docker Image

on:
  push:
    branches: [main]
  workflow_dispatch:

concurrency:
  group: demo-app-main-build
  cancel-in-progress: true

permissions:
  contents: write
  packages: write
  id-token: write

jobs:
  build-sign-verify:
    if: github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest

    steps:
      - name: Checkout source code
        uses: actions/checkout@v4
        with:
          fetch-depth: 0

      - name: Set up Docker Buildx
        uses: docker/setup-buildx-action@v3

      - name: Log in to GitHub Container Registry
        uses: docker/login-action@v3
        with:
          registry: ghcr.io
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}

      - name: Install Cosign
        uses: sigstore/cosign-installer@v4.1.4

      - name: Build and push Docker image
        id: build
        uses: docker/build-push-action@v6
        with:
          context: .
          push: true
          tags: |
            ghcr.io/sumanthcloudm-sudo/demo-app:signed
            ghcr.io/sumanthcloudm-sudo/demo-app:${{ github.sha }}

      - name: Sign Docker image
        env:
          DIGEST: ${{ steps.build.outputs.digest }}
        run: |
          cosign sign --yes \
            ghcr.io/sumanthcloudm-sudo/demo-app@${DIGEST}

      - name: Verify Docker image signature
        env:
          DIGEST: ${{ steps.build.outputs.digest }}
        run: |
          cosign verify \
            ghcr.io/sumanthcloudm-sudo/demo-app@${DIGEST} \
            --certificate-identity="https://github.com/sumanthcloudm-sudo/demo-app/.github/workflows/build-and-sign.yml@refs/heads/main" \
            --certificate-oidc-issuer="https://token.actions.githubusercontent.com"

      - name: Update GitOps deployment
        env:
          DIGEST: ${{ steps.build.outputs.digest }}
        shell: bash
        run: |
          set -euo pipefail

          git fetch origin main

          if [ "$(git rev-parse FETCH_HEAD)" != "$GITHUB_SHA" ]; then
              echo "Newer commit detected."
              exit 1
          fi

          FILE="deploy/staging/deployment.yaml"
          IMAGE="ghcr.io/sumanthcloudm-sudo/demo-app@${DIGEST}"

          # Update signed image digest
          sed -i "s|image: ghcr.io/sumanthcloudm-sudo/demo-app.*|image: ${IMAGE}|" "$FILE"

          # Update source commit annotation
          grep -q 'gitops-source-sha:' "$FILE"

          sed -i "s|gitops-source-sha:.*|gitops-source-sha: \"${GITHUB_SHA}\"|" "$FILE"

          # Display configured replicas
          echo "Configured deployment replicas:"
          grep 'replicas:' "$FILE"

          # Configure Git identity
          git config user.name "github-actions[bot]"
          git config user.email "41898282+github-actions[bot]@users.noreply.github.com"

          # Commit updated deployment
          git add "$FILE"

          if git diff --cached --quiet; then
              echo "Deployment is already up to date."
              exit 0
          fi

          git commit -m "Deploy signed image for $GITHUB_SHA"

          git push origin HEAD:main
```

### 2.4 Check the workflow run in GitHub

After pushing a code change to `main`, open the repository on GitHub.

1. Select the **Actions** tab.
2. Open **Build Sign and Verify Docker Image**.
3. Select the latest run for your push.
4. Confirm that the checkout, Docker build and push, Cosign installation, signing, signature verification, and GitOps deployment update steps complete successfully.

**Expected result:** The workflow completes successfully. GHCR contains the `signed` tag and the commit-SHA tag. The workflow signs the image digest using keyless Cosign signing and verifies that signature. The staging deployment manifest is updated to reference that digest.

**Step 2 complete:** GitHub Actions builds and pushes the application image, signs it with Cosign using GitHub OIDC, verifies the signature, and updates the staging deployment manifest.

---

## Step 3 – Set up local Kubernetes and Kyverno ("The Bouncer")

### What this step does

In this step, you will create a local Kubernetes cluster using **kind** (Kubernetes in Docker), install **Kyverno** into that cluster using Helm, and apply the repository's image-signature policy.

Think of Kyverno as the Kubernetes admission "bouncer":

- An unsigned image should be rejected when Kubernetes tries to create its Pod.
- An image signed by the approved GitHub Actions workflow should be allowed.
- The policy checks the signing identity of this repository's `main` branch workflow.

The repository already contains the policy:

[`policies/verify-image.yaml`](policies/verify-image.yaml)

### 3.1 Prerequisites

Complete Step 1 and Step 2 first. In particular:

- Docker Desktop or Docker Engine must be installed and running.
- The signed image must have been successfully built and pushed by the Step 2 GitHub Actions workflow.
- You must be working from the root of the cloned `demo-app` repository.

Install these command-line tools on your laptop:

| Tool | Purpose | Version check |
|---|---|---|
| kind | Creates a local Kubernetes cluster using Docker containers as Kubernetes nodes. | `kind version` |
| kubectl | Connects to and manages the Kubernetes cluster. | `kubectl version --client` |
| Helm | Installs Kyverno into the cluster. | `helm version` |
| Docker | Runs the kind node containers. | `docker --version` |

### 3.2 Install kind, kubectl, and Helm

Choose the instructions for your operating system. The commands below install the tools; they do not create the cluster yet.

#### Windows 10/11 – PowerShell

Install kind:

```powershell
winget install Kubernetes.kind
```

Install kubectl:

```powershell
winget install Kubernetes.kubectl
```

Install Helm:

```powershell
winget install Helm.Helm
```

Close and reopen PowerShell or Git Bash after installation so that the updated PATH is loaded.

#### Ubuntu Linux / Ubuntu on WSL2

Install kubectl:

```bash
sudo snap install kubectl --classic
```

Install Helm:

```bash
sudo snap install helm --classic
```

Install kind for an AMD64/x86-64 machine:

```bash
curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.33.0/kind-linux-amd64
```

For an ARM64 machine, use the ARM64 binary instead:

```bash
curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.33.0/kind-linux-arm64
```

Make the downloaded binary executable:

```bash
chmod +x ./kind
```

Move kind into a directory on your PATH:

```bash
sudo mv ./kind /usr/local/bin/kind
```

#### macOS

Install kind, kubectl, and Helm using Homebrew:

```bash
brew install kind kubectl helm
```

### 3.3 Check the installed versions

Open a new terminal and run each command separately.

Check kind:

```bash
kind version
```

Check kubectl:

```bash
kubectl version --client
```

Check Helm:

```bash
helm version
```

Check Docker:

```bash
docker --version
```

Confirm that Docker is running:

```bash
docker info
```

**Expected result:** Each tool prints its version. Docker must be running without a daemon or connection error before you create the kind cluster. The commands above report the versions actually installed; they do not imply that every operating system package manager installs the same release.

Official installation references:

- [kind Quick Start and installation](https://kind.sigs.k8s.io/docs/user/quick-start/)
- [Kubernetes kubectl installation](https://kubernetes.io/docs/tasks/tools/)
- [Helm installation guide](https://helm.sh/docs/intro/install/)

### 3.4 Create the local Kubernetes cluster

Make sure Docker Desktop or Docker Engine is running.

Create a cluster named `signing-demo`:

```bash
kind create cluster --name signing-demo --wait 5m
```

kind creates the Kubernetes control-plane node as a Docker container and configures a kubectl context named `kind-signing-demo`.

Check the available kind clusters:

```bash
kind get clusters
```

Check the active kubectl context:

```bash
kubectl config current-context
```

If another context is active, switch to the kind cluster:

```bash
kubectl config use-context kind-signing-demo
```

Check that the Kubernetes nodes are ready:

```bash
kubectl get nodes
```

Check the Kubernetes client and server versions:

```bash
kubectl version
```

**Expected result:** `kind get clusters` lists `signing-demo`, the current context is `kind-signing-demo`, and `kubectl get nodes` shows the control-plane node in `Ready` status.

### 3.5 Install Argo CD in the same kind cluster

#### What is Argo CD?

Argo CD is a GitOps continuous-delivery tool for Kubernetes. GitOps means that the desired application configuration is stored in a Git repository. Argo CD reads that configuration and checks whether the resources running in Kubernetes match it.

For example, a Git repository may contain a Kubernetes Deployment that says:
- Which container image Kubernetes should run.
- How many application replicas should run.
- Which ports and environment settings the application needs.

Argo CD can detect changes to these files and synchronize the Kubernetes cluster with the configuration stored in Git. This helps keep deployments consistent and makes Git the source of truth for the desired application configuration.

#### Why do we need Argo CD in this POC?

The tools in this project have different responsibilities:

- **GitHub Actions:** builds the Java application container image and pushes it to GHCR.
- **Cosign:** signs the built image so its origin can be verified.
- **Argo CD:** reads Kubernetes deployment files from Git and applies the desired configuration to the cluster.
- **Kyverno:** checks the image signature when Kubernetes receives a Pod creation request. It rejects images that do not meet the trusted-signature policy.

Argo CD manages deployment from Git. It does not build or sign container images, and it does not replace Kyverno's signature-verification policy.

We will install Argo CD into the **same `signing-demo` kind cluster** created in Step 3.4. Do not create another cluster.

#### Understand the main Argo CD components

The Argo CD installation contains several components. You do not need to install each one separately; the installation manifest deploys them for you.

| Component | What it does |
|---|---|
| **argocd-server** | Provides the Argo CD API and web interface. Users and automation communicate with Argo CD through this component. |
| **argocd-repo-server** | Connects to Git repositories, downloads the repository content, and prepares Kubernetes manifests for Argo CD. |
| **argocd-application-controller** | Continuously compares the desired configuration from Git with the actual resources in Kubernetes. It performs synchronization when requested or configured. |
| **argocd-redis** | Provides temporary in-memory storage used by Argo CD components for caching and coordination. |
| **argocd-applicationset-controller** | Helps generate and manage Argo CD Applications from templates, useful when managing multiple applications or environments. |
| **argocd-notifications-controller** | Sends notifications about application events and status when notification triggers and services are configured. |
| **argocd-dex-server** | Provides an optional identity service for certain authentication integrations. Its use depends on the Argo CD configuration. |

In simple terms: the **repo server reads Git**, the **application controller compares and synchronizes Kubernetes resources**, and the **API server provides the interface** used to manage Argo CD.

#### Install Argo CD

**1. Confirm that kubectl is connected to the correct cluster.**

Run:

```bash
kubectl config current-context
```

Expected output:

```text
kind-signing-demo
```

If the output shows a different context, switch to the POC cluster:

```bash
kubectl config use-context kind-signing-demo
```

A Kubernetes context tells `kubectl` which cluster and credentials to use. This check prevents you from accidentally installing Argo CD into another cluster.

**2. Create the Argo CD namespace.**

Run:

```bash
kubectl create namespace argocd
```

A namespace is a logical area inside a Kubernetes cluster for grouping related resources. Argo CD will run in the namespace named `argocd`.

If the namespace already exists, Kubernetes may report that it already exists; you can continue.

**3. Download and apply the Argo CD installation manifest.**

Run:

```bash
kubectl apply --server-side --force-conflicts -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
```

This command downloads the official Argo CD installation YAML from the Argo CD project and asks Kubernetes to create the required Argo CD resources in the `argocd` namespace.

What the command options mean:

- `kubectl apply`: creates the resources or updates them if they already exist.
- `--server-side`: asks the Kubernetes API server to manage the apply operation. This avoids the client-side apply annotation-size limit that can affect large custom resource definitions.
- `--force-conflicts`: allows this apply operation to take ownership when server-side field ownership conflicts occur. Use it here for this installation procedure.
- `-n argocd`: selects the `argocd` namespace.
- `-f URL`: reads the installation YAML from the supplied URL.

The URL uses the moving `stable` release channel. This is convenient for a learning POC; for a repeatable production installation, use a manifest URL pinned to a specific Argo CD release.

**4. Wait for the Argo CD deployments to become available.**

Run:

```bash
kubectl wait --for=condition=Available deployment --all -n argocd --timeout=300s
```

Kubernetes needs time to download the Argo CD container images and start the components. This command waits for the deployments in the `argocd` namespace to become available, for up to five minutes.

#### Check the Argo CD installation

**1. Check the pods and readiness.**

```bash
kubectl get pods -n argocd
```

Pods run the Argo CD components. Check the `STATUS` and `READY` columns. The pods should reach `Running` status and show their required containers as ready. Initial startup can take a few minutes.

**2. Check the deployments and services.**

```bash
kubectl get deployments -n argocd
kubectl get services -n argocd
```

Deployments show the Argo CD components managed by Kubernetes. Services provide stable network endpoints that allow the components to communicate.

**3. Check the Argo CD version.**

```bash
kubectl get deployments -n argocd -o jsonpath='{range .items[*]}{.metadata.name}{": "}{range .spec.template.spec.containers[*]}{.image}{" "}{end}{"\\n"}{end}'
```

The output displays the container image used by each deployment. The version tag at the end of an image name identifies the Argo CD release deployed. If an image uses a digest or a non-standard tag, inspect the full image reference rather than assuming a version number.

**4. Check the Kubernetes client and server versions.**

```bash
kubectl version
```

This displays the Kubernetes client version and the Kubernetes server version running in the kind cluster. It is not the Argo CD version; use the deployment image command above to inspect Argo CD's version.

**Expected result:** Argo CD resources are created in the `argocd` namespace, its deployments become available, and its pods show `Running` with the required containers ready. The deployment image references show which Argo CD version is installed.

**Step 3.5 complete:** Argo CD is installed in the existing `signing-demo` kind cluster. You have checked its pods, deployments, services, and deployed version. The next step installs Kyverno, which enforces the trusted-image signature policy.

Official references:
- [Argo CD – Architecture](https://argo-cd.readthedocs.io/en/stable/operator-manual/architecture/)
- [Argo CD – Installation](https://argo-cd.readthedocs.io/en/stable/getting_started/)
- [Argo CD – Try Argo CD locally with kind](https://argo-cd.readthedocs.io/en/stable/try_argo_cd_locally/)

### 3.6 Install Kyverno using Helm

Kyverno must run in its own namespace. Add the official Kyverno Helm repository:

```bash
helm repo add kyverno https://kyverno.github.io/kyverno/
```

Update the Helm repository information:

```bash
helm repo update
```

Install Kyverno into the dedicated `kyverno` namespace:

```bash
helm install kyverno kyverno/kyverno --version 3.10.0 --namespace kyverno --create-namespace
```

This command pins the Helm chart version to `3.10.0`. The Helm chart version and Kyverno application version are different version numbers; check the chart's application version when changing the chart version.

Wait for Kyverno's deployments to become ready:

```bash
kubectl wait --for=condition=Available deployment --all -n kyverno --timeout=180s
```

List the Kyverno pods:

```bash
kubectl get pods -n kyverno
```

Check the installed Helm release:

```bash
helm list -n kyverno
```

**Expected result:** The Kyverno deployments become available and the Kyverno pods reach `Running` or `Completed` status as appropriate. The Helm release named `kyverno` appears in the `kyverno` namespace.

Official reference: [Kyverno installation guide](https://kyverno.io/docs/installation/installation/).

### 3.7 Review the Kyverno image-signature policy

Open [`policies/verify-image.yaml`](policies/verify-image.yaml). This is the policy already present in the repository:

```yaml
apiVersion: kyverno.io/v1
kind: ClusterPolicy
metadata:
  name: verify-demo-app-signature
spec:
  background: false
  webhookConfiguration:
    timeoutSeconds: 30
  rules:
    - name: require-github-workflow-signature
      match:
        any:
          - resources:
              kinds:
                - Pod
      verifyImages:
        - type: SigstoreBundle
          imageReferences:
            - "ghcr.io/sumanthcloudm-sudo/demo-app:*"
            - "ghcr.io/sumanthcloudm-sudo/demo-app@*"
          failureAction: Enforce
          required: true
          mutateDigest: true
          verifyDigest: true
          attestors:
            - entries:
                - keyless:
                    issuer: "https://token.actions.githubusercontent.com"
                    subject: "https://github.com/sumanthcloudm-sudo/demo-app/.github/workflows/build-and-sign.yml@refs/heads/main"
                    rekor:
                      url: "https://rekor.sigstore.dev"
```

**How the policy works:**

1. It applies to Kubernetes Pod creation.
2. It checks images under `ghcr.io/sumanthcloudm-sudo/demo-app`, whether referenced by tag or digest.
3. It requires a Sigstore bundle and verifies the image signature.
4. It trusts the GitHub Actions OIDC issuer `https://token.actions.githubusercontent.com`.
5. It accepts the workflow identity for this repository's `main` branch: `https://github.com/sumanthcloudm-sudo/demo-app/.github/workflows/build-and-sign.yml@refs/heads/main`.
6. `failureAction: Enforce` means a failed or missing signature causes admission to be denied. `mutateDigest: true` and `verifyDigest: true` make the policy use and verify the immutable image digest.

### 3.8 Apply the ClusterPolicy in Enforce mode

From the repository root, apply the policy:

```bash
kubectl apply -f policies/verify-image.yaml
```

Check that the ClusterPolicy exists:

```bash
kubectl get clusterpolicy verify-demo-app-signature
```

Inspect its rules and validation status:

```bash
kubectl describe clusterpolicy verify-demo-app-signature
```

**Expected result:** Kubernetes reports that the ClusterPolicy was created or configured. The policy is named `verify-demo-app-signature`, and its signature-verification rule uses `failureAction: Enforce`.

**Step 3 complete:** The local kind cluster is running, Kyverno is installed, and the ClusterPolicy is applied in Enforce mode. The policy trusts signatures from the specified GitHub Actions workflow identity. The next step can test that an unsigned image is blocked and a correctly signed image is admitted.

---

## Step 4 – Test the unsigned and signed images

### What this step does

Run two separate commands against the local kind cluster:

1. Try to create a Pod using the unsigned image. Kyverno should block it.
2. Try to create a Pod using the signed image. Kyverno should allow it.

Complete Steps 1–3 first. Keep Docker, the kind cluster, and Kyverno running.

**Use the exact image names for this POC.** Do not type the placeholder `<your-registry>`.

| Test | Image |
|---|---|
| Unsigned – should be blocked | `ghcr.io/sumanthcloudm-sudo/demo-app:unsigned` |
| Signed – should be allowed | `ghcr.io/sumanthcloudm-sudo/demo-app:signed` |

### 4.1 Confirm the Kubernetes context

Run:

```bash
kubectl config current-context
```

Expected output:

```text
kind-signing-demo
```

If a different context is active, switch to the POC cluster:

```bash
kubectl config use-context kind-signing-demo
```

### 4.2 Test 1 – Unsigned image (should FAIL)

Run this command:

```bash
kubectl run test-bad --image=ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

**Expected result:** Kyverno rejects the Pod creation request because the unsigned image does not have a signature from the trusted GitHub Actions workflow. The terminal should show an admission-denied error.

**Screenshot 1:** Capture the terminal showing the command and Kyverno's rejection message. This is evidence that the unsigned image was blocked.

### 4.3 Test 2 – Signed image (should PASS)

After Test 1, run this second command:

```bash
kubectl run test-good --image=ghcr.io/sumanthcloudm-sudo/demo-app:signed
```

**Expected result:** Kyverno allows Kubernetes to create the Pod because the image has a valid signature from the trusted GitHub Actions workflow.

Check the Pod status:

```bash
kubectl get pod test-good
```

The `STATUS` column should show `Running`. If it is still starting, wait for it:

```bash
kubectl wait --for=condition=Ready pod/test-good --timeout=180s
```

**Screenshot 2:** Capture the output showing `test-good` with `Running` status.

**Note:** Admission approval and successful image startup are separate checks. If the Pod shows `ImagePullBackOff`, check that the GHCR package is public or that the kind cluster has permission to pull the image. If it shows another error, inspect the Pod:

```bash
kubectl describe pod test-good
```

### 4.4 Clean up the successful test Pod

After capturing the screenshot, delete the test Pod:

```bash
kubectl delete pod test-good
```

The `test-bad` Pod is normally not created because Kyverno rejects its admission request.

### 4.5 Demo result

Show the two test results:

- **Test 1:** Kyverno blocks the unsigned image.
- **Test 2:** Kyverno allows the signed image, and the Pod reaches `Running`.

This demonstrates that the Kubernetes admission policy rejects unsigned images and accepts images signed by the trusted GitHub Actions workflow.

**Step 4 complete:** Both image tests have been performed and screenshots have been captured.

---
