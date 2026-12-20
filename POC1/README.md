# POC1 — Container Signing and Automated Deployment Gate

## POC1 overview

This POC demonstrates a Kubernetes deployment gate for container images. An image built locally without the approved signature must be rejected. An image built and signed by the trusted GitHub Actions workflow using Cosign keyless signing must be admitted.

**Security flow:** Java application → Docker image → GitHub Container Registry (GHCR) → GitHub Actions build → Cosign keyless signature using GitHub OIDC → Kyverno admission verification → Kubernetes Pod.

All Kubernetes testing runs locally with Docker and kind. GitHub Actions and GHCR provide the automated build, signing, and image storage.

**Repository:** https://github.com/sumanthcloudm-sudo/demo-app  
**POC1 folder:** https://github.com/sumanthcloudm-sudo/demo-app/tree/main/POC1  
**GitHub Actions:** https://github.com/sumanthcloudm-sudo/demo-app/actions

## Terminology

- **Docker:** Builds and runs container images.
- **Dockerfile:** Instructions for packaging the Java application into a container.
- **Maven:** Builds the Java project and packages it as a JAR. The POC1 Dockerfile runs Maven in its build stage.
- **GHCR:** GitHub Container Registry; stores the container images.
- **GitHub Actions:** Runs the automated image build and signing workflow.
- **Cosign:** Signs and verifies container images.
- **Keyless signing / OIDC:** Lets GitHub Actions obtain a short-lived signing identity without storing a static private signing key.
- **Image digest:** An immutable SHA-256 identifier for exact image content. A tag can be changed; a digest identifies a specific image.
- **kind:** Runs a local Kubernetes cluster inside Docker.
- **kubectl:** The command-line tool used to communicate with Kubernetes.
- **Helm:** Installs applications such as Kyverno into Kubernetes.
- **Kyverno:** Kubernetes policy engine that verifies image signatures before allowing matching Pods to be created.
- **ClusterPolicy:** A Kyverno policy that can apply across the cluster.
- **Enforce:** Policy mode that rejects a resource when required verification fails.
- **GHCR package visibility:** Controls whether Kubernetes can pull an image. Signature verification and permission to pull an image are separate checks.

## POC1 files — open in this order

Open these files in the GitHub repository:

| Order | File | Purpose |
|---|---|---|
| 1 | [DemoApp.java](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/POC1/src/main/java/com/demo/DemoApp.java) | Java HTTP application that returns a Hello World response. |
| 2 | [pom.xml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/POC1/pom.xml) | Maven project configuration and Java 21 compiler settings. |
| 3 | [Dockerfile](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/POC1/Dockerfile) | Builds the JAR with Maven and Java 21, then runs it with Java 21 JRE. |
| 4 | [build-and-sign.yml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/POC1/.github/workflows/build-and-sign.yml) | POC1 workflow copy stored with the POC1 project. |
| 5 | [verify-image-signature.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/POC1/kyverno/verify-image-signature.yaml) | POC1 Kyverno policy; enforces signatures for POC1 image tags. |
| 6 | [Executable GitHub Actions workflow](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/.github/workflows/poc1-trigger.yml) | Root-level workflow GitHub Actions actually discovers and runs. |

**Important workflow detail:** GitHub Actions automatically discovers workflows only in the repository-root `.github/workflows/` directory. Therefore, `POC1/.github/workflows/build-and-sign.yml` is the POC1 project copy; the executable workflow is `.github/workflows/poc1-trigger.yml`. The signing identity in the Kyverno policy must match the executable workflow path exactly.

The trusted POC1 workflow identity is:

```text
https://github.com/sumanthcloudm-sudo/demo-app/.github/workflows/poc1-trigger.yml@refs/heads/main
```

The OIDC issuer is:

```text
https://token.actions.githubusercontent.com
```

## Prerequisites

- Ubuntu Linux, or Windows 10/11 with WSL2 and Ubuntu.
- Docker Engine running, or Docker Desktop with WSL2 integration enabled.
- Internet access.
- GitHub access to this repository.
- Permission to push images to `ghcr.io/sumanthcloudm-sudo/demo-app`.
- Recommended: about 8 GB free RAM and 20 GB free disk space.

On Windows, run the Linux commands below in the Ubuntu/WSL2 terminal, not PowerShell.

## Install the required software

Install the tools in the order below. If a tool is already installed, check it in the next section instead of reinstalling it.

### 1. Docker

Docker builds the application image and runs the kind Kubernetes node.

On Ubuntu / Ubuntu on WSL2:

```bash
sudo apt update
sudo apt install -y ca-certificates curl git
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker "$USER"
```

Log out and back in, or restart the WSL2 Ubuntu session, so the Docker group membership takes effect. If your Ubuntu environment uses systemd, start Docker:

```bash
sudo systemctl enable --now docker
```

If Docker Desktop is already providing Docker to WSL2, start Docker Desktop and enable WSL integration for Ubuntu. Do not install a second Docker engine unnecessarily.

### 2. kind

kind creates the local Kubernetes cluster inside Docker.

For Linux AMD64:

```bash
curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.30.0/kind-linux-amd64
chmod +x ./kind
sudo install -o root -g root -m 0755 ./kind /usr/local/bin/kind
rm ./kind
```

For Linux ARM64, download `kind-linux-arm64` instead.

### 3. kubectl

kubectl sends commands to the Kubernetes cluster.

For Linux AMD64:

```bash
curl -LO "https://dl.k8s.io/release/v1.34.0/bin/linux/amd64/kubectl"
sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl
rm kubectl
```

For Linux ARM64, use the `arm64` binary instead of `amd64`.

### 4. Helm

Helm installs Kyverno into Kubernetes.

```bash
sudo snap install helm --classic
```

### 5. Git

Git downloads the repository.

```bash
sudo apt update
sudo apt install -y git
```

### 6. Java and Maven (optional local installation)

The POC1 Dockerfile uses Maven and Java 21 inside its build container. A local Java/Maven installation is not required for the Docker build. Install them only if you also want to compile and run the Java application directly on your laptop.

## Check each software version

Run:

```bash
docker --version
docker buildx version
git --version
kind version
kubectl version --client
helm version
docker info
```

Each version command should print version information. `docker info` should complete successfully and show that the Docker engine is reachable.

The POC1 Docker build stage uses Maven 3.9 and Java 21, and the runtime stage uses Java 21 JRE.

## Step 1 — Get the POC1 source code

Clone the repository and enter the POC1 folder:

```bash
git clone https://github.com/sumanthcloudm-sudo/demo-app.git
cd demo-app
cd POC1
pwd
ls -la
```

The POC1 directory contains `src/`, `pom.xml`, `Dockerfile`, `kyverno/`, and the POC1 workflow copy under `.github/workflows/`.

Run the following Docker build commands from the repository root (`demo-app`), unless the command explicitly says otherwise.

## Step 2 — Build and push an unsigned image (Test 1 image)

This image is intentionally built locally and is not signed by the approved GitHub Actions workflow. Kyverno must reject it.

Return to the repository root:

```bash
cd ..
pwd
```

Build the image using the POC1 Dockerfile and POC1 directory as the build context:

```bash
docker build -f POC1/Dockerfile -t ghcr.io/sumanthcloudm-sudo/demo-app:poc1-unsigned POC1
docker image ls ghcr.io/sumanthcloudm-sudo/demo-app
```

### Sign in to GHCR

Create a GitHub Personal Access Token (classic) with package write permission. Do not put the token in the repository or share it.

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

Expected: Docker completes the layer uploads and reports the pushed image digest.

## Step 3 — GitHub Actions builds and signs the official image

Open the [GitHub Actions page](https://github.com/sumanthcloudm-sudo/demo-app/actions).

Select **POC1 - Build and Sign Container**. Run the workflow from the `main` branch using **Run workflow**, or push a change under `POC1/` if the executable workflow's path filter is configured for that folder.

The intended POC1 workflow steps are:

1. Check out the repository.
2. Set up Docker Buildx.
3. Log in to GHCR using the GitHub Actions token.
4. Install Cosign.
5. Build the image from `POC1/Dockerfile` using `POC1` as the build context.
6. Push the `poc1-signed` and commit-specific image tags.
7. Sign the image by its immutable digest using GitHub OIDC.
8. Verify the signature against the POC1 workflow identity.

Expected: the workflow completes with **Success** and publishes:

```text
ghcr.io/sumanthcloudm-sudo/demo-app:poc1-signed
```

The signed image is signed by digest, not by relying on a mutable tag. The GitHub Actions job uses OIDC and does not require a long-lived Cosign private key.

## Step 4 — Create or select the local kind cluster

Check for existing clusters first:

```bash
kind get clusters
```

The existing POC1 test environment uses the cluster named `signing-demo` and the kubectl context `kind-signing-demo`. If it is already listed, reuse it.

Only if the cluster does not exist and you have been instructed to create it, run:

```bash
kind create cluster --name signing-demo --wait 5m
```

Select the context and verify the node:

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

**Important:** Do not delete or recreate the existing cluster as part of this guide. Do not touch the separate POC3 cluster.

## Step 5 — Install Kyverno

Helm is the package manager; Kyverno is the policy engine installed by Helm.

Check whether Kyverno is already installed:

```bash
helm list -n kyverno
kubectl get pods -n kyverno
```

If Kyverno is already installed and its Pods are Running, do not install it again.

If it is not installed, add the Kyverno chart repository and install it:

```bash
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update
helm install kyverno kyverno/kyverno --version 3.9.2 --namespace kyverno --create-namespace
```

Wait for the Kyverno deployments:

```bash
kubectl wait --for=condition=Available deployment --all -n kyverno --timeout=300s
kubectl get pods -n kyverno
```

Expected: Kyverno Pods are Running and deployments are available.

## Step 6 — Apply the POC1 Kyverno signature policy

Open [POC1/kyverno/verify-image-signature.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/POC1/kyverno/verify-image-signature.yaml).

The policy name in this POC1 file is:

```text
poc1-verify-demo-app-signature
```

It applies to POC1 image tags beginning with `poc1-`, uses `failureAction: Enforce`, and trusts the keyless signature from the root-level executable POC1 workflow identity.

Apply it from the repository root:

```bash
kubectl apply -f POC1/kyverno/verify-image-signature.yaml
kubectl get clusterpolicy poc1-verify-demo-app-signature
```

Expected: the policy is listed and its READY column is `True`.

The current Kyverno version may print a deprecation warning for the older `kyverno.io/v1 ClusterPolicy` API. The warning alone is not a failure; check the policy readiness and the admission tests.

## Step 7 — Test 1: unsigned image must be blocked

Confirm that kubectl is using the POC1 cluster:

```bash
kubectl config current-context
```

Try to create a Pod using the unsigned image:

```bash
kubectl run poc1-test-unsigned --image=ghcr.io/sumanthcloudm-sudo/demo-app:poc1-unsigned
```

**Expected result:** Kyverno rejects Pod creation and reports that the image has no matching trusted signature.

This is a successful negative test: an unsigned image is blocked at admission.

## Step 8 — Test 2: signed image must be admitted

First confirm that the GitHub Actions build-and-sign workflow completed successfully and that the `poc1-signed` image is available in GHCR.

Create the Pod:

```bash
kubectl run poc1-test-signed --image=ghcr.io/sumanthcloudm-sudo/demo-app:poc1-signed
kubectl get pod poc1-test-signed
kubectl wait --for=condition=Ready pod/poc1-test-signed --timeout=180s
```

Check the application log:

```bash
kubectl logs poc1-test-signed
```

**Expected result:** Kyverno admits the signed image, the Pod reaches `1/1 Running`, and the application prints:

```text
POC 1 Java application listening on port 8080
```

If admission succeeds but the Pod does not start, inspect its events:

```bash
kubectl describe pod poc1-test-signed
```

A signature check and the ability to pull an image are separate. Make sure the GHCR package is public for this local demonstration, or configure image-pull credentials if it is private.

## Step 9 — Final verification

Run:

```bash
kubectl get clusterpolicy poc1-verify-demo-app-signature
kubectl get pods
```

Expected results:

| Test | Expected result |
|---|---|
| Unsigned image `poc1-unsigned` | Rejected by Kyverno |
| Signed image `poc1-signed` | Admitted by Kyverno |
| Signed test Pod | `1/1 Running` |

## Demo evidence and conclusion

Capture these three pieces of evidence for the demonstration:

1. GitHub Actions run showing the image build, Cosign signing, and signature verification succeeded.
2. Terminal output showing the unsigned image rejected by Kyverno.
3. Terminal output showing the signed image admitted, the Pod Ready, and the Java application startup log.

**Conclusion:** POC1 demonstrates that Kubernetes admission can reject an unsigned container image and allow an image signed by the approved GitHub Actions workflow using Cosign keyless signing.

**Scope:** This README covers POC1 only. It does not change, configure, or document POC3.
