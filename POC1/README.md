# POC 1: Container Signing and Automated Deployment Gate

**Repository:** https://github.com/sumanthcloudm-sudo/demo-app
**Workflow file:** `.github/workflows/build-and-sign.yml`
**Policy file:** `POC1/kyverno/verify-image-signature.yaml`
**Image registry:** `ghcr.io/sumanthcloudm-sudo/demo-app`

---

## Overview

This POC builds a small local version of a "digital stamp" system for container images, plus a "security bouncer" that enforces it.

- Every image built by the GitHub Actions workflow is signed with Cosign, using GitHub's OIDC identity. No static private keys are stored anywhere.
- A local Kubernetes cluster (kind) runs Kyverno, which checks every new pod's image at admission time.
- If the image came from our workflow and carries a valid signature, the pod is allowed to run.
- If the image is unsigned or was signed by something else, Kyverno blocks the pod before it starts.

Everything runs on your laptop. No cloud account is needed.

**What this POC proves:** a container built and pushed outside the pipeline cannot run in the cluster.

---

## Terminology

| Term | Meaning |
|------|---------|
| **Docker** | Builds and runs container images. |
| **GHCR (GitHub Container Registry)** | Stores our images at `ghcr.io`. |
| **GitHub Actions** | GitHub's automation system. Our workflow builds and signs the image on pushes to `main`. |
| **Cosign (Sigstore)** | Signs container images and verifies those signatures. |
| **Keyless signing** | Signing without a stored private key. The workflow proves its identity with a short-lived GitHub OIDC token. |
| **OIDC token** | A short-lived identity token GitHub issues to a running workflow. |
| **Digest** | A fixed fingerprint of an image, written as `sha256:...`. Signing by digest is more reliable than signing by tag, because tags can be moved. |
| **Tag** | A human-readable label on an image, such as `poc1-signed`. |
| **kind (Kubernetes in Docker)** | Runs a full Kubernetes cluster inside Docker on your laptop. |
| **Kubernetes (K8s)** | The system that runs containers and manages them. |
| **Pod** | The smallest unit Kubernetes runs. Our test pods are `test-bad` and `test-good`. |
| **Admission controller** | A component that accepts or rejects objects before they are created in the cluster. |
| **Kyverno** | A Kubernetes policy engine that acts as the admission controller for our policy. |
| **ClusterPolicy** | A Kyverno rule that applies across the whole cluster. Ours is `poc1-verify-demo-app-signature`. |
| **Enforce mode** | Kyverno blocks violating pods instead of only reporting them. |
| **kubectl** | The command-line tool that talks to the cluster. |
| **Helm** | A package manager for Kubernetes, used to install Kyverno. |

---

## Prerequisites

- **Ubuntu:** any recent version, with admin rights.
- **Mac:** a recent macOS, with admin rights.
- **Windows:** Windows 10 or 11 with admin rights and WSL 2 with Ubuntu. Run every command in the Ubuntu terminal, not PowerShell.
- A GitHub account with access to GitHub Actions and GHCR.
- About 8 GB of free RAM, 20 GB of free disk space, and an internet connection.

---

## Install Each Tool

Install the tools in this order. Run each command separately and wait for it to finish before running the next one.

### 1. Docker

- **Ubuntu and Windows (WSL2 terminal):**
  ```bash
  curl -fsSL https://get.docker.com | sudo sh
  sudo usermod -aG docker $USER
  ```
  Log out and back in (or restart your WSL2 session) before continuing.
- **Mac:**
  ```bash
  brew install --cask docker
  ```
  Open Docker from Applications and wait until it has started.

### 2. kind

- **Ubuntu and Windows:**
  ```bash
  curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.27.0/kind-linux-amd64
  sudo install -o root -g root -m 0755 kind /usr/local/bin/kind
  ```
- **Mac:**
  ```bash
  brew install kind
  ```

### 3. kubectl

- **Ubuntu and Windows:**
  ```bash
  curl -LO https://dl.k8s.io/release/v1.34.0/bin/linux/amd64/kubectl
  sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl
  ```
- **Mac:**
  ```bash
  brew install kubectl
  ```

### 4. Helm

- **Ubuntu and Windows:**
  ```bash
  curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
  ```
- **Mac:**
  ```bash
  brew install helm
  ```

### 5. Cosign

- **Ubuntu and Windows:**
  ```bash
  curl -O -L https://github.com/sigstore/cosign/releases/latest/download/cosign-linux-amd64
  sudo install -m 0755 cosign-linux-amd64 /usr/local/bin/cosign
  ```
- **Mac:**
  ```bash
  brew install cosign
  ```

### 6. Git

- **Ubuntu and Windows:**
  ```bash
  sudo apt-get update
  sudo apt-get install -y git
  ```
- **Mac:**
  ```bash
  brew install git
  ```

---

## Check Each Version

| Tool | Command | Expected output |
|------|---------|-----------------|
| Docker | `docker --version` | Docker version 27.x.x or newer |
| kind | `kind version` | kind v0.27.0 |
| kubectl | `kubectl version --client` | Client Version: v1.34.0 |
| Helm | `helm version` | v3.x.x |
| Cosign | `cosign version` | 2.x or newer |
| Git | `git --version` | git version 2.4x.x |

If a command says "command not found," that tool is not on your PATH. Re-run its install command.

---

## Steps 1 to 5: Files and Commands

Run these from the root of the `demo-app` repository.

### Step 1: Build, sign, and push through GitHub Actions

**Open this file first:**

- `.github/workflows/build-and-sign.yml`: runs on pushes to `main` that touch the `POC1/` folder. It:
  1. Builds the image from `./POC1` using `./POC1/Dockerfile`.
  2. Pushes it as `ghcr.io/sumanthcloudm-sudo/demo-app:poc1-signed` and `ghcr.io/sumanthcloudm-sudo/demo-app:poc1-<commit SHA>`.
  3. Signs the image by its digest with Cosign, using the workflow's OIDC identity.
  4. Verifies the signature against the expected identity and issuer.

**To trigger the run manually:**

1. Open the repository on GitHub and click the **Actions** tab.
2. Select **POC1 - Build and Sign Container** in the left sidebar.
3. Click **Run workflow**, choose `main`, and click **Run workflow** again.

**Expected:** every step finishes green, especially the Sign and Verify steps.

**Confirm the signed image is in the registry:**

```bash
docker pull ghcr.io/sumanthcloudm-sudo/demo-app:poc1-signed
```

**Expected:** the image downloads and prints a `Digest: sha256:...` line.

**Note on paths:** the workflow only runs when files under `POC1/` change. A push that touches only the workflow file will not start a build, so use the manual Run workflow button in that case.

### Step 2: Create the kind cluster

```bash
kind create cluster --name poc1
```

**What it does:** creates a local Kubernetes cluster named `poc1` inside Docker and points kubectl at it.

**Expected:** a message that the cluster is ready.

**If it already exists:** the cluster from an earlier attempt can be reused. Check with `kind get clusters`.

### Step 3: Install Kyverno

```bash
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update
helm install kyverno kyverno/kyverno -n kyverno --create-namespace
```

Check that it is running:

```bash
kubectl get pods -n kyverno
```

**Expected:** the admission, background, cleanup, and reports controller pods all show `Running` with `READY 1/1`.

**If Kyverno is already installed:** `helm install` will fail with "cannot re-use a name." That is fine. The pods check above is the real test.

### Step 4: Apply the Kyverno policy

**Open this file first:**

- `POC1/kyverno/verify-image-signature.yaml`: a ClusterPolicy in `Enforce` mode. It:
  1. Matches any Pod.
  2. Requires images matching `ghcr.io/sumanthcloudm-sudo/demo-app:poc1-*` to carry a keyless Cosign signature.
  3. Accepts only signatures made by the `build-and-sign.yml` workflow on `refs/heads/main`, issued by `https://token.actions.githubusercontent.com`.
  4. Blocks the pod if the signature is missing or does not match.

**Apply it:**

```bash
kubectl apply -f ./POC1/kyverno/verify-image-signature.yaml
```

**Expected:**

```
clusterpolicy.kyverno.io/poc1-verify-demo-app-signature created
```

A warning that ClusterPolicy is deprecated in newer Kyverno versions is normal for this POC.

**If the file is not found:** locate it with `find . -name "verify-image-signature.yaml"` from the repo root, then apply the path it prints.

### Step 5: Test and demo

#### Test 1: Unsigned image must be blocked

```bash
kubectl run test-bad --image=ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

**Expected:** the command fails with an admission webhook error from Kyverno. The error names the policy `poc1-verify-demo-app-signature` and says no matching signatures were found. The pod is not created.

**Screenshot:** capture this error for your documentation.

#### Test 2: Signed image must be allowed

```bash
kubectl run test-good --image=ghcr.io/sumanthcloudm-sudo/demo-app:poc1-signed
kubectl get pod test-good
```

**Expected:** `pod/test-good created`, then `STATUS Running` with `READY 1/1`.

**If you see `AlreadyExists`:** an earlier test-good pod is still present. Delete it, then run the create command again:

```bash
kubectl delete pod test-good
```

---

## Demo Summary

The demo shows two results in one 10-minute run:

| Test | Image | Result |
|------|-------|--------|
| test-bad | `demo-app:unsigned` | Blocked by Kyverno at admission |
| test-good | `demo-app:poc1-signed` | Created and Running |

Kyverno checks the image signature against the GitHub workflow identity. A container built and pushed outside the pipeline cannot run in this cluster.

---

## Cleanup

When the demo is finished, remove the test pods and the cluster:

```bash
kubectl delete pod test-good --ignore-not-found
kubectl delete pod test-bad --ignore-not-found
kind delete cluster --name poc1
```
