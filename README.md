# DevOps POC 1: Container Signing and Automated Deployment Gate

## 1. POC purpose

This POC demonstrates how Kubernetes blocks an unsigned container image and allows an image signed by the approved GitHub Actions workflow.

**Flow:** Build an unsigned image locally → GitHub Actions builds and signs the official image with Cosign using GitHub OIDC → Kyverno verifies the image signature when Kubernetes creates a Pod.

**Tools:** Git, Docker, GitHub Actions, GHCR, Cosign, kind, kubectl, Helm, and Kyverno.

## 2. Start here: POC 1 shared folder

All prepared files required for POC 1 are available in the **POC1 folder inside the shared folder**.

1. Open the shared folder.
2. Go to the **POC1** folder.
3. Find all the prepared POC 1 files and folders.
4. Download or copy the files to your laptop.
5. Follow this README step by step to install the tools and execute POC 1.

**Important:** Use the files already provided in the POC1 shared folder.

## 3. Install prerequisites

Install the tools for your operating system. Start Docker before running the POC commands.

### Windows 10/11 — PowerShell

```powershell
winget install --id Git.Git -e
winget install --id Docker.DockerDesktop -e
winget install Kubernetes.kind
winget install Kubernetes.kubectl
winget install Helm.Helm
```

Start Docker Desktop. Use Git Bash for the POC commands.

### Ubuntu Linux / Ubuntu on WSL2 — Bash

Install Git prerequisites:

```bash
sudo apt update
sudo apt install -y git ca-certificates curl
```

Install Docker Engine by following the [official Docker Ubuntu installation guide](https://docs.docker.com/engine/install/ubuntu/). Complete the apt repository setup, then install and start Docker:

```bash
sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo systemctl enable --now docker
sudo usermod -aG docker "$USER"
newgrp docker
```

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

For ARM64, use `kind-linux-arm64` in the download URL.

### macOS — Terminal

```bash
brew install git kind kubectl helm
brew install --cask docker
```

Start Docker Desktop from Applications.

### Check installed versions

Run these commands in Git Bash, Ubuntu Bash, or macOS Terminal:

```bash
git --version
docker --version
docker buildx version
kind version
kubectl version --client
helm version
docker info
```

## 4. Get the repository and build an unsigned image

If you have not already cloned the repository:

```bash
git clone https://github.com/sumanthcloudm-sudo/demo-app.git
cd demo-app
```

Run the following commands from the repository root (the folder containing the Dockerfile):

```bash
docker build -t ghcr.io/sumanthcloudm-sudo/demo-app:unsigned .
docker image ls ghcr.io/sumanthcloudm-sudo/demo-app
```

### Sign in to GitHub Container Registry (GHCR)

A laptop needs its own registry authentication. The GitHub Actions `GITHUB_TOKEN` is not automatically available on your laptop.

1. Create a [GitHub personal access token (classic)](https://github.com/settings/tokens) with the `write:packages` scope.
2. Sign in using Git Bash:

```bash
read -rp "GitHub username: " GH_USERNAME
read -rsp "GitHub PAT (classic): " CR_PAT
echo
printf '%s' "$CR_PAT" | docker login ghcr.io -u "$GH_USERNAME" --password-stdin
unset CR_PAT
```

Expected: `Login Succeeded`.

Do not put the token in this README, source code, screenshots, or Git commits. Your account must have permission to publish to this GHCR package.

Push the unsigned image:

```bash
docker push ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

This unsigned image is used for Test 1.

## 5. Run GitHub Actions to build and sign the official image

The workflow file is available in the shared folder. Open the [build-and-sign.yml file](https://accidion-my.sharepoint.com/personal/prem_makkena_accidion_com/Documents/AccIDion%20-%20Shared%20Team%20Folder/Engineering-Docs/Infra-doc/POC1%20README/.github/workflows/build-and-sign.yml?web=1) to access it.

1. Push your POC 1 files to the repository's `main` branch.
2. Open the repository on GitHub and select **Actions**.
3. Select **Build Sign and Verify Docker Image**.
4. Open the latest run and wait for it to complete successfully.

The workflow builds and pushes the image to GHCR, signs its image digest using Cosign keyless signing with GitHub OIDC, verifies the signature, and updates the deployment manifest. The deployment manifest is also included in the POC1 shared folder under:

`deploy/staging/deployment.yaml`

**Important:** Test 2 uses the exact digest written to the deployment manifest by the workflow. Do not substitute the mutable `:signed` tag.

## 6. Create the local kind cluster

Make sure Docker is running:

```bash
kind create cluster --name signing-demo --wait 5m
kind get clusters
kubectl config current-context
```

The context should be `kind-signing-demo`. If needed, switch to it:

```bash
kubectl config use-context kind-signing-demo
kubectl get nodes
```

Expected: the control-plane node is Ready.

## 7. Install Kyverno

Helm is used to install Kyverno into the Kubernetes cluster. Installing Helm on your laptop does not install Kyverno.

```bash
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update
helm install kyverno kyverno/kyverno --version 3.10.0 --namespace kyverno --create-namespace
kubectl wait --for=condition=Available deployment --all -n kyverno --timeout=180s
kubectl get pods -n kyverno
```

Expected: Kyverno Pods are running and its deployments are available.

## 8. Apply the Kyverno signature policy

The policy file is [policies/verify-image.yaml](policies/verify-image.yaml). It trusts keyless signatures from the specified GitHub Actions workflow identity and uses Enforce mode to reject images without a valid trusted signature.

```bash
kubectl apply -f policies/verify-image.yaml
kubectl get clusterpolicy verify-demo-app-signature
kubectl describe clusterpolicy verify-demo-app-signature
```

Expected: the `verify-demo-app-signature` ClusterPolicy is created.

## 9. Test 1 — unsigned image must be blocked

Confirm the active cluster:

```bash
kubectl config current-context
```

Run:

```bash
kubectl run test-bad --image=ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

**Expected result:** Kyverno rejects Pod creation because the unsigned image does not have a valid signature from the trusted GitHub Actions workflow. Save a screenshot of the rejection.

## 10. Test 2 — signed image must be allowed

Wait until the GitHub Actions workflow has completed successfully and updated `deploy/staging/deployment.yaml`.

Run these commands from the repository root to read the signed image digest from that file and create a Pod:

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

**Expected result:** Kyverno admits the Pod because the exact image digest has a valid signature from the trusted GitHub Actions workflow. The Pod should become Ready. Save a screenshot showing the successful Pod.

If the Pod shows `ImagePullBackOff`, inspect it:

```bash
kubectl describe pod test-good
```

Admission approval and successful image pulling are separate checks. Confirm that the GHCR package is public or that the cluster has permission to pull it.

## 11. Cleanup

After saving the test evidence:

```bash
kubectl delete pod test-good
kind delete cluster --name signing-demo
```

## 12. Expected POC result

| Test | Expected result |
|---|---|
| Test 1: unsigned image | Blocked by Kyverno. |
| Test 2: signed image | Admitted by Kyverno; Pod becomes Ready. |

**Demo evidence to capture:**
1. GitHub Actions run showing successful build, signing, and verification.
2. Test 1 terminal output showing the unsigned image was rejected.
3. Test 2 terminal output showing the signed image was admitted and the Pod became Ready.

**Security result:** Kubernetes admission control allows only container images signed by the trusted GitHub Actions workflow.
