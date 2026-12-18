# DevOps POC 1: Container Signing and Automated Deployment Gate

## 1. POC purpose


## GitHub Test Repository

Open the GitHub repository to access the POC 1 project:

[POC 1 – GitHub Test Repository](https://github.com/sumanthcloudm-sudo/demo-app)

Start with this README and follow the instructions step by step.
This POC demonstrates how Kubernetes blocks an unsigned container image and allows an image signed by the approved GitHub Actions workflow.

**Flow:** Build an unsigned image locally → GitHub Actions builds and signs the official image with Cosign using GitHub OIDC → Kyverno verifies the image signature when Kubernetes creates a Pod.

**Tools:** Git, Docker, GitHub Actions, GHCR, Cosign, kind, kubectl, Helm, and Kyverno.

## 2. Start here: POC 1 shared folder

All POC 1 files are organized in the shared team folder:

**AccIDion - Shared Team Folder → Engineering-Docs → Infra-doc → POC1 README**

Follow this order:

1. Open the shared team folder and go to **Engineering-Docs → Infra-doc → POC1 README**.
2. Review the POC 1 folder and its prepared files and subfolders.
3. Use the provided project files when building the application and Docker image.
4. Use the provided GitHub Actions workflow for building, signing, and verifying the image.
5. Use the provided Kyverno policy and deployment files for the Kubernetes tests.
6. Follow Sections 3–12 of this README in order to install the tools, configure the local cluster, and run both tests.

The shared folder contains the prepared POC 1 files. Refer to those files by their folder and file names; there is no need to search for separate file links.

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

## 5. Run GitHub Actions to build and sign the official image

Use the workflow file already provided in the shared folder:

`.github/workflows/build-and-sign.yml`

Find it inside **POC1 README → .github → workflows**.

1. Push your POC 1 files to the repository's `main` branch.
2. Open the repository on GitHub and select **Actions**.
3. Select **Build Sign and Verify Docker Image**.
4. Open the latest run and wait for it to complete successfully.

The workflow builds and pushes the image to GHCR, signs its image digest using Cosign keyless signing with GitHub OIDC, verifies the signature, and updates the deployment manifest. The deployment manifest is provided in the shared folder at:

`deploy/staging/deployment.yaml`

Find it inside **POC1 README → deploy → staging**.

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

Use the Kyverno policy file provided in the shared folder:

`policies/verify-image.yaml`

Find it inside **POC1 README → policies**. It trusts keyless signatures from the specified GitHub Actions workflow identity and uses Enforce mode to reject images without a valid trusted signature.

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
