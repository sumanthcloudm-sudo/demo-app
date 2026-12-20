# POC 1 — Container Signing and Automated Deployment Gate

## 1. POC1 overview

This POC proves that a Kubernetes cluster can reject a container image that has no trusted signature and admit an image signed by the approved GitHub Actions workflow.

**Security flow:** Docker builds the Java application image → an unsigned image is pushed for the negative test → GitHub Actions builds and pushes the official image → Cosign signs its immutable digest using GitHub OIDC (keyless signing) → Kyverno verifies the signature at Kubernetes admission.

Everything is demonstrated locally with Docker and kind. GitHub Actions and GHCR are used for the automated build and image registry.

**POC1 repository:** https://github.com/sumanthcloudm-sudo/demo-app

## 2. Terminology

- **Docker:** Builds and runs container images.
- **Dockerfile:** Instructions used to package the Java application into an image.
- **GHCR:** GitHub Container Registry; stores the container images.
- **GitHub Actions:** Runs the automated build and signing workflow.
- **Cosign:** Signs and verifies container images.
- **Keyless signing / OIDC:** Allows the GitHub Actions workflow to obtain a short-lived signing identity without storing a static private signing key.
- **Image digest:** The immutable SHA-256 identifier of an image. A tag can move; a digest identifies exact image content.
- **kind:** Runs a local Kubernetes cluster inside Docker.
- **kubectl:** Sends commands to the Kubernetes cluster.
- **Helm:** Installs applications such as Kyverno into Kubernetes.
- **Kyverno:** Kubernetes policy engine. It checks image signatures before allowing matching Pods to be created.
- **ClusterPolicy:** A Kyverno policy that applies across the cluster.
- **Enforce:** Policy mode that rejects a resource when the required verification fails.
- **GHCR package visibility:** Determines whether the cluster can pull an image. A policy-approved image still needs to be pullable by Kubernetes.

## 3. Repository files — open in this order

Open the files from the repository link above:

| Order | Path | Purpose |
|---|---|---|
| 1 | `src/main/java/com/demo/DemoApp.java` | Java Hello World HTTP application. |
| 2 | `pom.xml` | Java project metadata and Java 21 compiler properties. |
| 3 | `Dockerfile` | Builds the application with JDK 21 and runs it with JRE 21. |
| 4 | `.github/workflows/poc1-trigger.yml` | GitHub Actions workflow that builds, pushes, signs, and verifies the POC1 image. |
| 5 | `policies/verify-image.yaml` | Kyverno policy that trusts the POC1 workflow identity and enforces signature verification. |
| 6 | `deploy/staging/deployment.yaml` | Existing Kubernetes Deployment manifest in the repository. |
| 7 | `deploy/staging/service.yaml` | Existing Kubernetes Service manifest in the repository. |

**Workflow filename:** The executable workflow currently lives at `.github/workflows/poc1-trigger.yml`. GitHub Actions discovers workflow files from this root-level directory. The signing certificate identity must therefore name this exact path.

**Policy name:** The deployed policy is named `verify-demo-app-signature`. Do not use `poc1-verify-demo-app-signature` unless you intentionally create a separate policy.

## 4. Prerequisites

- Ubuntu Linux, or Windows 10/11 with WSL2 and Ubuntu.
- Docker running.
- Internet access.
- GitHub access to `sumanthcloudm-sudo/demo-app`.
- Permission to push the image to `ghcr.io/sumanthcloudm-sudo/demo-app`.
- About 8 GB free RAM and 20 GB free disk space recommended.

Run all commands below in one Ubuntu/WSL2 Bash terminal. On Windows, do not mix PowerShell commands with the Linux commands in this guide.

## 5. Install the required software

Install in this order. If a tool is already installed, check its version in Section 6 before reinstalling it.

### 5.1 Docker Engine

Docker runs the local Kubernetes node container and builds the application image.

On Ubuntu / Ubuntu on WSL2:

```bash
sudo apt update
sudo apt install -y ca-certificates curl git
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker "$USER"
```

Log out and back in, or restart the WSL2 Ubuntu session, so the Docker group membership takes effect. Then start Docker if your environment uses systemd:

```bash
sudo systemctl enable --now docker
```

If Docker Desktop provides the Docker engine to WSL2, start Docker Desktop in Windows and enable WSL integration for your Ubuntu distribution instead of installing a second engine.

### 5.2 kind

kind creates the local Kubernetes cluster.

For Linux AMD64:

```bash
curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.30.0/kind-linux-amd64
chmod +x ./kind
sudo install -o root -g root -m 0755 ./kind /usr/local/bin/kind
rm ./kind
```

For Linux ARM64, use the `kind-linux-arm64` download instead.

### 5.3 kubectl

kubectl communicates with Kubernetes.

For Linux AMD64:

```bash
curl -LO "https://dl.k8s.io/release/v1.34.0/bin/linux/amd64/kubectl"
sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl
rm kubectl
```

For Linux ARM64, use the Kubernetes `arm64` binary instead of `amd64`.

### 5.4 Helm

Helm installs Kyverno into the cluster.

```bash
sudo snap install helm --classic
```

### 5.5 Git

Git downloads the repository and its files.

```bash
sudo apt update
sudo apt install -y git
```

### 5.6 Cosign

Cosign is installed by the POC1 GitHub Actions workflow using the `sigstore/cosign-installer` action. You do not need a local Cosign installation to run the two Kubernetes admission tests in this guide.

## 6. Check each software version

Run:

```bash
git --version
docker --version
docker buildx version
kind version
kubectl version --client
helm version
docker info
```

The tools must respond with version information, and `docker info` must complete successfully. The POC1 Dockerfile uses Java 21 inside the build container, so a local Java or Maven installation is not required for the Docker build.

## 7. Get the POC1 source code

Clone the repository:

```bash
git clone https://github.com/sumanthcloudm-sudo/demo-app.git
cd demo-app
pwd
ls
```

Run the remaining repository commands from this `demo-app` directory, where the root-level `Dockerfile` is located.

## 8. Step 1 — Build and push an unsigned image (negative-test image)

The unsigned image is deliberately built on the laptop. It is not signed by the approved GitHub Actions workflow. Kyverno should reject it.

Build the image:

```bash
docker build -t ghcr.io/sumanthcloudm-sudo/demo-app:poc1-unsigned .
docker image ls ghcr.io/sumanthcloudm-sudo/demo-app
```

### Sign in to GHCR

Create a GitHub Personal Access Token (classic) with package write permission. Keep the token private.

```bash
read -rp "GitHub username: " GH_USERNAME
read -rsp "GitHub PAT: " CR_PAT
echo
printf '%s' "$CR_PAT" | docker login ghcr.io -u "$GH_USERNAME" --password-stdin
unset CR_PAT
```

Expected: `Login Succeeded`.

Push the unsigned image:

```bash
docker push ghcr.io/sumanthcloudm-sudo/demo-app:poc1-unsigned
```

Expected: Docker reports that the image layers were pushed. This image is used in Test 1.

## 9. Step 2 — GitHub Actions builds and signs the official image

The POC1 workflow file is:

`.github/workflows/poc1-trigger.yml`

Open the repository on GitHub:

https://github.com/sumanthcloudm-sudo/demo-app/actions

Select **POC1 - Build and Sign Container**. Run it from the `main` branch using **Run workflow**, or push a change to one of the paths watched by the workflow.

The workflow performs these actions:

1. Checks out the repository.
2. Sets up Docker Buildx.
3. Logs in to GHCR using the GitHub Actions token.
4. Installs Cosign.
5. Builds the image using the repository-root Dockerfile.
6. Pushes the `poc1-signed` and commit-specific tags to GHCR.
7. Signs the image by its immutable digest using GitHub OIDC.
8. Verifies the signature against the expected workflow identity.

The trusted identity configured for this POC1 workflow is:

```text
https://github.com/sumanthcloudm-sudo/demo-app/.github/workflows/poc1-trigger.yml@refs/heads/main
```

The OIDC issuer is:

```text
https://token.actions.githubusercontent.com
```

Expected: the GitHub Actions run completes with a **Success** result. The signed image is:

```text
ghcr.io/sumanthcloudm-sudo/demo-app:poc1-signed
```

## 10. Step 3 — Create or select the local kind cluster

First check whether the cluster already exists:

```bash
kind get clusters
```

If `signing-demo` is not listed, create it:

```bash
kind create cluster --name signing-demo --wait 5m
```

Select the POC1 cluster context:

```bash
kubectl config use-context kind-signing-demo
kubectl config current-context
kubectl get nodes
```

Expected context:

```text
kind-signing-demo
```

The control-plane node should show `Ready`.

**Important:** If you already have the working `kind-signing-demo` cluster, reuse it. Do not delete or recreate other clusters.

## 11. Step 4 — Install Kyverno

Helm installs Kyverno into Kubernetes. Helm itself is not Kyverno.

Check whether Kyverno is already installed:

```bash
helm list -n kyverno
kubectl get pods -n kyverno
```

If Kyverno is not installed, add its Helm repository and install the chart:

```bash
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update
helm install kyverno kyverno/kyverno --version 3.9.2 --namespace kyverno --create-namespace
```

Wait for Kyverno deployments:

```bash
kubectl wait --for=condition=Available deployment --all -n kyverno --timeout=300s
kubectl get pods -n kyverno
```

Expected: Kyverno Pods are `Running` and deployments are available.

## 12. Step 5 — Apply the image-signature policy

The policy file is:

`policies/verify-image.yaml`

It requires a valid Sigstore bundle signature from the POC1 GitHub Actions workflow. Its failure action is `Enforce`, so an image without a matching trusted signature is rejected.

Apply the policy:

```bash
kubectl apply -f policies/verify-image.yaml
kubectl get clusterpolicy verify-demo-app-signature
```

Expected: the policy is listed and its READY status is `True`.

The older `kyverno.io/v1 ClusterPolicy` API may display a deprecation warning in newer Kyverno versions. That warning does not mean the policy failed to load. The readiness and admission test results determine whether it is working.

## 13. Step 6 — Test 1: unsigned image must be blocked

Make sure the current context is the POC1 cluster:

```bash
kubectl config current-context
```

Create a Pod using the unsigned image:

```bash
kubectl run poc1-test-unsigned --image=ghcr.io/sumanthcloudm-sudo/demo-app:poc1-unsigned
```

**Expected result:** Kyverno rejects the request and reports that no matching trusted signature was found.

This is a successful negative test: the unsigned image is blocked before Kubernetes creates the Pod.

## 14. Step 7 — Test 2: signed image must be admitted

The GitHub Actions run must finish successfully first. Then create a Pod using the image tag pushed by that workflow:

```bash
kubectl run poc1-test-signed --image=ghcr.io/sumanthcloudm-sudo/demo-app:poc1-signed
kubectl get pod poc1-test-signed
kubectl wait --for=condition=Ready pod/poc1-test-signed --timeout=180s
```

Check the application log:

```bash
kubectl logs poc1-test-signed
```

**Expected result:** Kyverno admits the signed image, the Pod reaches `1/1 Running`, and the application prints its startup message.

This is a successful positive test: the image signed by the approved GitHub Actions workflow is allowed to run.

If the Pod cannot pull the image, inspect it:

```bash
kubectl describe pod poc1-test-signed
```

Signature admission and image pulling are separate checks. Confirm that the GHCR package is public or that the cluster has credentials to pull a private package.

## 15. Final verification

Run:

```bash
kubectl get clusterpolicy verify-demo-app-signature
kubectl get pods
```

Expected policy status: `READY True`.

Expected POC1 test results:

| Test | Expected outcome |
|---|---|
| Unsigned image `poc1-unsigned` | Blocked by Kyverno |
| Signed image `poc1-signed` | Admitted by Kyverno |
| Signed test Pod | `1/1 Running` |

## 16. Demo evidence and conclusion

Capture these three items for the POC1 demonstration:

1. GitHub Actions run showing successful image build, Cosign signing, and signature verification.
2. Terminal output showing the unsigned image rejected by Kyverno.
3. Terminal output showing the signed image admitted, the Pod Ready, and the application startup log.

**POC1 conclusion:** The local Kubernetes admission gate rejects an unsigned container image and permits an image signed by the trusted GitHub Actions workflow using Cosign keyless signing.

**Scope:** This document covers POC1 — Container Signing and Automated Deployment Gate — only. It does not change or document POC3.
