# DevOps POC 1: Container Signing and Automated Deployment Gate

## 1. POC overview

This POC demonstrates how to stop unsigned container images from running in Kubernetes.

**Workflow:** A developer builds and pushes an unsigned Java image to GHCR. GitHub Actions builds the release image, signs it with Cosign using GitHub OIDC, and verifies the signature. A local kind cluster runs Kyverno, which checks image signatures when Pods are created. The unsigned image should be rejected; the trusted signed image should be admitted.

**Tools:** Git, Docker, GHCR, GitHub Actions, Cosign, kind, kubectl, Helm, and Kyverno.

## 2. Repository files

| File or folder | Purpose |
|---|---|
| [Dockerfile](Dockerfile) | Builds and runs the Java application. |
| [src/](src/) and [pom.xml](pom.xml) | Java source and Maven configuration. |
| [.github/workflows/build-and-sign.yml](.github/workflows/build-and-sign.yml) | Builds, pushes, signs, and verifies the image. |
| [policies/verify-image.yaml](policies/verify-image.yaml) | Kyverno image-signature policy. |
| [deploy/](deploy/) | Kubernetes deployment and service manifests. |
| [argocd/](argocd/) | Additional Argo CD configuration; not required for this POC's tests. |

The Dockerfile compiles the Java application with Java 21 and runs it with a Java 21 runtime image. Java and Maven do not need to be installed on your laptop for the Docker build.

## 3. Prerequisites

Install the tools for your operating system. Docker must be running before building images or creating the kind cluster.

### Windows 10/11 — PowerShell

```powershell
winget install --id Git.Git -e
winget install --id Docker.DockerDesktop -e
winget install Kubernetes.kind
winget install Kubernetes.kubectl
winget install Helm.Helm
```

Start Docker Desktop. Open a new Git Bash terminal for the commands below.

### Ubuntu Linux / Ubuntu on WSL2 — Bash

**1. Update Ubuntu and install Git prerequisites:**

```bash
sudo apt update
sudo apt install -y git ca-certificates curl
```

**2. Install Docker Engine:**

Open the [official Docker Ubuntu installation guide](https://docs.docker.com/engine/install/ubuntu/). Under **Install using the apt repository**, complete Step 1 to set up Docker's apt repository. Then complete Step 2 by running:

```bash
sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
```

**3. Start Docker:**

```bash
sudo systemctl enable --now docker
```

**4. Verify Docker:**

```bash
sudo docker run hello-world
docker --version
```

**5. Allow your Linux user to access Docker:**

The following commands allow you to run Docker and kind without prefixing every command with `sudo`:

```bash
sudo usermod -aG docker "$USER"
newgrp docker
docker run hello-world
docker info
```

If group membership is not active in your current session, log out of Ubuntu and sign in again, then run `docker info`.

**Security note:** Membership in the `docker` group grants root-level privileges on the machine. Only add trusted users to this group.

**Note:** The Docker installation command works only after you have completed the repository setup in the official guide. On WSL2, Docker service startup with systemctl requires systemd to be enabled.

Install kubectl and Helm:

```bash
sudo snap install kubectl --classic
sudo snap install helm --classic
```

Install kind on AMD64/x86-64:

```bash
curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.33.0/kind-linux-amd64
chmod +x ./kind
sudo mv ./kind /usr/local/bin/kind
```

For ARM64, replace kind-linux-amd64 in the download URL with kind-linux-arm64.

### macOS — Terminal

Install Homebrew if needed from [brew.sh](https://brew.sh/), then run:

```bash
brew install git kind kubectl helm
brew install --cask docker
```

Start Docker Desktop from Applications.

### Verify installations

Run in Git Bash, Ubuntu Bash, or macOS Terminal:

```bash
git --version
docker --version
docker buildx version
kind version
kubectl version --client
helm version
docker info
```

Each version command should print a version. docker info should connect successfully to Docker Engine.

## 4. Build and push the unsigned image

### 4.1 Clone the repository

```bash
git clone https://github.com/sumanthcloudm-sudo/demo-app.git
cd demo-app
```

If you already cloned the repository, open a terminal in that repository instead. Run the commands from the directory containing the Dockerfile.

### 4.2 Build the image

```bash
docker build -t ghcr.io/sumanthcloudm-sudo/demo-app:unsigned .
docker image ls ghcr.io/sumanthcloudm-sudo/demo-app
```

Expected: the image list includes the unsigned tag.

### 4.3 Authenticate to GHCR

A laptop needs its own registry authentication. The GITHUB_TOKEN used by GitHub Actions is not automatically available on your laptop.

1. Create a [GitHub personal access token (classic)](https://github.com/settings/tokens) with the write:packages scope.
2. Ensure your GitHub account has permission to publish to this repository's GHCR package.
3. In Git Bash, enter your username and paste your token when prompted:

```bash
read -rp "GitHub username: " GH_USERNAME
read -rsp "GitHub PAT (classic): " CR_PAT
echo
printf '%s' "$CR_PAT" | docker login ghcr.io -u "$GH_USERNAME" --password-stdin
unset CR_PAT
```

Expected: Login Succeeded.

Never put the token in this README, source code, screenshots, or Git commits. Public access to this repository does not automatically grant permission to push to its GHCR package. If you use a fork, update the image names and trusted identity consistently in the workflow and Kyverno policy.

### 4.4 Push the unsigned image

```bash
docker push ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
docker image inspect ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

Expected: Docker completes the push. This image is intentionally unsigned and is used for Test 1.

## 5. Run GitHub Actions to build, sign, and verify

The workflow is [build-and-sign.yml](.github/workflows/build-and-sign.yml). It runs on a push to main or can be started manually with workflow_dispatch.

The workflow:
1. Checks out the repository and configures Docker Buildx.
2. Logs in to GHCR using the workflow's GITHUB_TOKEN.
3. Builds and pushes the signed and commit-SHA image tags.
4. Uses Cosign and GitHub OIDC to sign the image digest (keyless signing).
5. Verifies the signature and checks the expected GitHub workflow identity.
6. Updates deploy/staging/deployment.yaml to reference the signed image digest and pushes that change to main.

The workflow requires contents: write, packages: write, and id-token: write permissions.

**Check the run:** On GitHub, open the **Actions** tab, select **Build Sign and Verify Docker Image**, and open the latest run. Confirm that build, push, signing, verification, and the deployment-manifest update succeed. Wait for a successful run before continuing.

Image references:
- Unsigned test image: `ghcr.io/sumanthcloudm-sudo/demo-app:unsigned`
- Signed image: the workflow-generated immutable digest recorded in `deploy/staging/deployment.yaml` (for example, `ghcr.io/sumanthcloudm-sudo/demo-app@sha256:<digest>`).

The workflow signs the image digest, not the mutable `:signed` tag. Use the digest-pinned reference for the admission test so the exact image being tested is the image whose signature was verified.

## 6. Create the local Kubernetes cluster

Make sure Docker is running:

```bash
kind create cluster --name signing-demo --wait 5m
kind get clusters
kubectl config current-context
```

The context should be kind-signing-demo. If another context is active, switch to the POC cluster:

```bash
kubectl config use-context kind-signing-demo
kubectl get nodes
```

Expected: the signing-demo cluster exists and its control-plane node is Ready.

## 7. Install Kyverno with Helm

Helm is the package manager used to install Kyverno into Kubernetes. Installing Helm on your laptop does not install Kyverno; these commands install Kyverno into the cluster:

```bash
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update
helm install kyverno kyverno/kyverno --version 3.10.0 --namespace kyverno --create-namespace
```

Wait for Kyverno deployments and check the installation:

```bash
kubectl wait --for=condition=Available deployment --all -n kyverno --timeout=180s
kubectl get pods -n kyverno
helm list -n kyverno
```

Expected: the Kyverno release is listed and its deployments become available.

## 8. Apply the image-signature policy

The policy is [policies/verify-image.yaml](policies/verify-image.yaml). It checks Pod creation for images in this POC's GHCR namespace. It trusts keyless signatures from GitHub Actions OIDC for this repository's main-branch workflow. With failureAction: Enforce, a missing or invalid trusted signature causes Pod admission to be denied.

Apply and inspect the policy:

```bash
kubectl apply -f policies/verify-image.yaml
kubectl get clusterpolicy verify-demo-app-signature
kubectl describe clusterpolicy verify-demo-app-signature
```

Expected: the verify-demo-app-signature ClusterPolicy is present and its rule uses Enforce mode.

## 9. Run the two tests

Confirm that kubectl is using the POC cluster:

```bash
kubectl config current-context
```

Expected context: kind-signing-demo.

### Test 1 — unsigned image must be rejected

```bash
kubectl run test-bad --image=ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

**Expected result:** Kyverno denies Pod admission because the image does not have a valid signature from the trusted GitHub Actions workflow. Capture a screenshot of the rejection message.

### Test 2 — signed image must be admitted

After the GitHub Actions workflow completes successfully, it updates `deploy/staging/deployment.yaml` with the exact signed image digest. Read that digest-pinned image reference and use it for the test:

```bash
IMAGE="$(sed -n 's/^[[:space:]]*image:[[:space:]]*//p' deploy/staging/deployment.yaml | head -n 1)"

case "$IMAGE" in
  *@sha256:*) echo "Testing signed image: $IMAGE" ;;
  *) echo "Error: deployment manifest does not contain a digest-pinned image."; exit 1 ;;
esac

kubectl run test-good --image="$IMAGE"
kubectl get pod test-good
kubectl wait --for=condition=Ready pod/test-good --timeout=180s
```

**Expected result:** Kyverno admits the Pod because this exact image digest has a valid trusted signature. The Pod should reach Running/Ready. Capture a screenshot showing the successful Pod.

Using the digest from the workflow-updated manifest avoids relying on the mutable `:signed` tag and ensures the test checks the image that the workflow actually signed.

If the Pod shows ImagePullBackOff, inspect it:

```bash
kubectl describe pod test-good
```

Check that the GHCR package is public or that the cluster has permission to pull it. Admission approval and successful image startup are separate checks.

## 10. Cleanup

After capturing the successful-test screenshot:

```bash
kubectl delete pod test-good
```

To delete the local kind cluster when the demonstration is finished:

```bash
kind delete cluster --name signing-demo
```

## 11. Expected POC outcome

| Test | Expected outcome | What it demonstrates |
|---|---|---|
| Unsigned image | Rejected by Kyverno | Untrusted images cannot be admitted. |
| Signed image | Admitted; Pod becomes Ready | An image signed by the approved GitHub Actions workflow is trusted. |

**Demo evidence:**
1. GitHub Actions run showing successful build, signing, and verification.
2. Terminal output showing Test 1 rejected.
3. Terminal output showing Test 2 admitted and the Pod Ready.

**Security result:** Automated image signing and Kubernetes admission control enforce that only images signed by the trusted GitHub Actions workflow are allowed to run.
