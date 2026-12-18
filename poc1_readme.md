# DevOps POC 1: Container Signing and Automated Deployment Gate

## 1. POC purpose

This POC demonstrates how Kubernetes blocks an unsigned container image and allows an image signed by the approved GitHub Actions workflow.

**Main flow:** Build an unsigned image locally → GitHub Actions builds and signs the official image with Cosign using GitHub OIDC → Kyverno verifies the image signature when Kubernetes creates a Pod.

**Tools:** Git, Docker, GitHub Actions, GitHub Container Registry (GHCR), Cosign, kind, kubectl, Helm, and Kyverno.

## 2. GitHub repository

**Open the POC 1 test repository:**

[https://github.com/sumanthcloudm-sudo/demo-app](https://github.com/sumanthcloudm-sudo/demo-app)

All POC 1 project files are maintained in this repository. Review the files in the following order.

## 3. Project files — open in this order

| Order | GitHub file or folder | What it is used for |
|---|---|---|
| 1 | [Dockerfile](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/Dockerfile) | Defines how the Hello World Java application is packaged into a Docker container image. |
| 2 | [pom.xml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/pom.xml) | Java project configuration and dependencies. |
| 3 | [Application source code](https://github.com/sumanthcloudm-sudo/demo-app/tree/main/src/main/java/com/demo) | Contains the Hello World application code that runs inside the container. |
| 4 | [GitHub Actions workflow — build-and-sign.yml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/.github/workflows/build-and-sign.yml) | Builds and pushes the image to GHCR, signs it with Cosign using GitHub OIDC, verifies the signature, and updates the deployment manifest with the signed image digest. |
| 5 | [Kyverno policy — verify-image.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/policies/verify-image.yaml) | Checks that the image has a trusted signature. It blocks unsigned or untrusted images. |
| 6 | [Kubernetes deployment — deployment.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/deploy/staging/deployment.yaml) | Defines the application Deployment. The workflow updates this file with the signed image digest. |
| 7 | [Kubernetes service — service.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/deploy/staging/service.yaml) | Defines how the application is exposed inside the Kubernetes cluster. |

**Important:** The GitHub Actions workflow and Kyverno policy must trust the same workflow identity. The configured identity is the `build-and-sign.yml` workflow on the repository's `main` branch.

## 4. Install prerequisites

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

Install Docker Engine by following the official Docker Engine installation instructions for Ubuntu. Complete the apt repository setup, then install and start Docker:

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

## 5. Get the repository and build an unsigned image

Clone the repository and move into its folder:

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

1. Create a GitHub personal access token (classic) in GitHub Settings → Developer settings → Personal access tokens with the `write:packages` scope.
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

## 6. Run GitHub Actions to build and sign the official image

Open the workflow file listed in Section 3:

[.github/workflows/build-and-sign.yml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/.github/workflows/build-and-sign.yml)

1. Push your POC 1 files to the repository's `main` branch.
2. Open the repository on GitHub and select **Actions**.
3. Select **Build Sign and Verify Docker Image**.
4. Open the latest run and wait for it to complete successfully.

The workflow builds and pushes the image to GHCR, signs its image digest using Cosign keyless signing with GitHub OIDC, verifies the signature, and updates the deployment manifest.

The deployment manifest is:

[deploy/staging/deployment.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/deploy/staging/deployment.yaml)

**Important:** Test 2 uses the exact digest written to the deployment manifest by the workflow. Do not substitute the mutable `:signed` tag.

## 7. Create the local kind cluster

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

## 8. Install Kyverno

Helm is used to install Kyverno into the Kubernetes cluster. Installing Helm on your laptop does not install Kyverno.

```bash
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update
helm install kyverno kyverno/kyverno --version 3.10.0 --namespace kyverno --create-namespace
kubectl wait --for=condition=Available deployment --all -n kyverno --timeout=180s
kubectl get pods -n kyverno
```

Expected: Kyverno Pods are running and its deployments are available.

## 9. Apply the Kyverno signature policy

Open the policy file listed in Section 3:

[policies/verify-image.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/policies/verify-image.yaml)

It trusts keyless signatures from the specified GitHub Actions workflow identity and uses Enforce mode to reject images without a valid trusted signature.

Run these commands from the repository root:

```bash
kubectl apply -f policies/verify-image.yaml
kubectl get clusterpolicy verify-demo-app-signature
kubectl describe clusterpolicy verify-demo-app-signature
```

Expected: the `verify-demo-app-signature` ClusterPolicy is created.

## 10. Test 1 — unsigned image must be blocked

Confirm the active cluster:

```bash
kubectl config current-context
```

Run:

```bash
kubectl run test-bad --image=ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

**Expected result:** Kyverno rejects Pod creation because the unsigned image does not have a valid signature from the trusted GitHub Actions workflow. Save a screenshot of the rejection.

## 11. Test 2 — signed image must be allowed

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

## 12. Cleanup

After saving the test evidence:

```bash
kubectl delete pod test-good
kind delete cluster --name signing-demo
```

## 13. Expected POC result

| Test | Expected result |
|---|---|
| Test 1: unsigned image | Blocked by Kyverno. |
| Test 2: signed image | Admitted by Kyverno; Pod becomes Ready. |

**Demo evidence to capture:**

1. GitHub Actions run showing successful build, signing, and verification.
2. Test 1 terminal output showing the unsigned image was rejected.
3. Test 2 terminal output showing the signed image was admitted and the Pod became Ready.

**Security result:** Kubernetes admission control allows only container images signed by the trusted GitHub Actions workflow.

**Scope:** This README covers POC 1 — Container Signing and Automated Deployment Gate only.
