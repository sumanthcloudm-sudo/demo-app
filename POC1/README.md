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

The Kubernetes testing environment runs locally on your laptop. GitHub Actions and GitHub Container Registry (GHCR) are used for automated image building, signing, and image storage.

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
| **Pod** | The smallest unit Kubernetes runs. Our test pods are `poc1-unsigned-check` and `poc1-signed-check`. |
| **Admission controller** | A component that accepts or rejects objects before they are created in the cluster. |
| **Kyverno** | A Kubernetes policy engine that acts as the admission controller for our policy. |
| **ClusterPolicy** | A Kyverno rule that applies across the whole cluster. Ours is `poc1-verify-demo-app-signature`. |
| **Enforce mode** | Kyverno blocks violating pods instead of only reporting them. |
| **kubectl** | The command-line tool that talks to the cluster. |
| **Helm** | A package manager for Kubernetes, used to install Kyverno. |

---

## Prerequisites

- **Ubuntu:** a recent 64-bit (AMD64) Ubuntu version, with sudo/admin rights.
- **Mac:** a recent macOS version, with admin rights and Homebrew installed.
- **Windows:** Windows 10 or 11 with WSL 2 and Ubuntu. Run Linux commands in the Ubuntu/WSL2 terminal, not PowerShell.
- A GitHub account with access to GitHub Actions and GHCR.
- About 8 GB of free RAM, 20 GB of free disk space, and an internet connection.
- On Windows: use Ubuntu on WSL2. This guide installs Docker Engine directly inside Ubuntu, so Docker Desktop is not required. Do not install a second Docker Engine if another Docker installation is already available in your Ubuntu terminal.

---

## Install Each Tool (Beginner-Friendly)

Follow this section from top to bottom. Choose the instructions for your computer. **Do not mix Windows PowerShell commands with Ubuntu commands.** If you use Windows with WSL2, open the **Ubuntu** app and run the Linux commands there.

### Before you start

You need:
- An internet connection and an account with administrator access.
- On Windows: Windows 10/11, WSL2, and an Ubuntu distribution. This guide installs Docker Engine **inside Ubuntu on WSL2**; Docker Desktop is not required.
- On Ubuntu Linux: a supported 64-bit Ubuntu installation.
- On Mac: macOS and Homebrew.

### 1. Git (install this first)

Git downloads the project files from GitHub.

- **Ubuntu / Windows WSL2 (run in Ubuntu):**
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

**Success check:** the last command prints a Git version number.

### 2. Docker Engine

Docker builds and runs containers. kind uses Docker to create the local Kubernetes cluster.

#### Ubuntu Linux / Windows WSL2

**Run these commands one at a time in the Ubuntu terminal.** Wait for each command to finish before running the next one.

1. Update Ubuntu's package list:

   ```bash
   sudo apt-get update
   ```

2. Install the packages needed to download Docker securely:

   ```bash
   sudo apt-get install -y ca-certificates curl
   ```

3. Create the folder for Docker's signing key:

   ```bash
   sudo install -m 0755 -d /etc/apt/keyrings
   ```

4. Download Docker's official signing key:

   ```bash
   sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
   ```

5. Allow Ubuntu to read the signing key:

   ```bash
   sudo chmod a+r /etc/apt/keyrings/docker.asc
   ```

6. Add Docker's official repository:

   ```bash
   echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
   ```

7. Update the package list again so Ubuntu can find Docker:

   ```bash
   sudo apt-get update
   ```

8. Install Docker Engine and its command-line tools:

   ```bash
   sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
   ```

9. Start Docker and enable it to start automatically when Ubuntu starts:

   ```bash
   sudo systemctl enable --now docker
   ```

   **WSL2 note:** This command requires systemd. If it fails because systemd or `systemctl` is unavailable, systemd must be enabled in your WSL2 Ubuntu distribution before continuing.

10. Allow your Ubuntu user to run Docker commands without `sudo`:

    ```bash
    sudo usermod -aG docker "$USER"
    ```

11. Apply the new group membership in the current terminal:

    ```bash
    newgrp docker
    ```

12. Check the installed Docker version:

    ```bash
    docker --version
    ```

13. Test Docker by running a sample container:

    ```bash
    docker run hello-world
    ```

**Success check:** The final command prints a message saying that your Docker installation is working.

**If you get a permission error:** close Ubuntu, reopen it, and run `docker run hello-world` again.

#### Mac

1. Install Docker Desktop with Homebrew:

   ```bash
   brew install --cask docker
   ```

2. Open **Docker** from Applications and wait until it has started.

3. Check the Docker version:

   ```bash
   docker --version
   ```

4. Test Docker:

   ```bash
   docker run hello-world
   ```

**Success check:** The hello-world container prints its success message.

### 3. kind

kind (Kubernetes IN Docker) creates a local Kubernetes cluster using Docker.

- **Ubuntu / Windows WSL2 (Ubuntu terminal, AMD64):**
  ```bash
  curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.27.0/kind-linux-amd64
  sudo install -o root -g root -m 0755 kind /usr/local/bin/kind
  rm -f ./kind
  kind version
  ```
- **Mac:**
  ```bash
  brew install kind
  kind version
  ```

**Success check:** `kind version` prints the installed kind version.

### 4. kubectl

kubectl is the command-line tool used to communicate with Kubernetes.

- **Ubuntu / Windows WSL2 (Ubuntu terminal, AMD64):**
  ```bash
  curl -LO https://dl.k8s.io/release/v1.34.0/bin/linux/amd64/kubectl
  sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl
  rm -f ./kubectl
  kubectl version --client
  ```
- **Mac:**
  ```bash
  brew install kubectl
  kubectl version --client
  ```

**Success check:** kubectl prints its client version.

### 5. Helm

Helm is a Kubernetes package manager. We use it later to install Kyverno. **Installing Helm does not install Kyverno.**

- **Ubuntu / Windows WSL2 (Ubuntu terminal):**
  ```bash
  curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
  helm version
  ```
- **Mac:**
  ```bash
  brew install helm
  helm version
  ```

**Success check:** Helm prints its version.

### 6. Final installation check

Run these commands in Ubuntu (or the Mac Terminal). Each should print version information:

```bash
git --version
docker --version
kind version
kubectl version --client
helm version
```

Finally, make sure Docker is working:

```bash
docker run hello-world
```

If all commands succeed, the required local tools are installed. Cosign is set up and run by GitHub Actions, so you do not need to install it on your laptop. Continue to **Steps 1 to 6: Files and Commands** below.

**Important:** The Linux download commands above are for AMD64 (x86-64). ARM64 computers need ARM64 binaries. On Windows WSL2, all commands in this section belong in the Ubuntu terminal except the single `wsl --shutdown` command, which belongs in PowerShell.
 
---

## Check Each Version

After installing the tools, run these commands. Each command should display the installed tool's version.

| Tool | Command | Expected output |
|------|---------|-----------------|
| Docker | `docker --version` | Docker version information |
| kind | `kind version` | kind version information |
| kubectl | `kubectl version --client` | Kubernetes client version |
| Helm | `helm version` | Helm version information |
| Git | `git --version` | Git version information |

If a command says "command not found," the tool may not be installed or may not be on your PATH. Re-run the relevant installation step and open a new terminal. For Docker, make sure the Docker Engine service is running on Ubuntu/WSL2, or Docker Desktop is running on Mac.

---

## Steps 1 to 6: Files and Commands

Run these from the root of the `demo-app` repository.

### Step 1: Build and push the unsigned image from your laptop

This image is pushed directly from your laptop without the GitHub Actions signing process. Kyverno should block it in Test 1.

**Build the Java application image** from the repository root:

```bash
docker build -t ghcr.io/sumanthcloudm-sudo/demo-app:poc1-unsigned -f ./POC1/Dockerfile ./POC1
```

**Log in to GitHub Container Registry (GHCR):**

1. Create a GitHub Personal Access Token (classic) with the `write:packages` permission. Keep the token private; do not paste it into this README or commit it to Git.
2. In your Ubuntu / WSL2 terminal, enter your token into a shell variable:

```bash
read -s -p "GitHub token: " GHCR_TOKEN; echo
```

3. Log in to GHCR. Replace `YOUR_GITHUB_USERNAME` with your GitHub username:

```bash
echo "$GHCR_TOKEN" | docker login ghcr.io -u YOUR_GITHUB_USERNAME --password-stdin
```

**Push the unsigned image:**

```bash
docker push ghcr.io/sumanthcloudm-sudo/demo-app:poc1-unsigned
```

**Expected:** Docker pushes the image and prints its digest. This image is deliberately unsigned; do not sign it.

### Step 2: Build, sign, and push through GitHub Actions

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

### Step 3: Create the kind cluster

Create the local Kubernetes cluster using Docker:

```bash
kind create cluster --name poc1
```

Check that kubectl is connected to the new cluster and that its node is ready:

```bash
kubectl config current-context
kubectl get nodes
```

**Expected:** the context is `kind-poc1` and the node shows `Ready`. If another context is active, switch to this cluster:

```bash
kubectl config use-context kind-poc1
```

**If the cluster already exists:** reuse it instead of creating it again. Check with `kind get clusters`.

### Step 4: Install Kyverno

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

### Step 5: Apply the Kyverno policy

**Open this file first:**

- `POC1/kyverno/verify-image-signature.yaml`: a ClusterPolicy in `Enforce` mode. It:
  1. Matches any Pod.
  2. Requires every image tag in `ghcr.io/sumanthcloudm-sudo/demo-app` (including `:unsigned` and `:poc1-signed`) to carry a keyless Cosign signature.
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

### Step 6: Test and demo

#### Test 1: Unsigned image must be blocked

```bash
kubectl run poc1-unsigned-check --image=ghcr.io/sumanthcloudm-sudo/demo-app:poc1-unsigned
```

**Expected:** the command fails with an admission webhook error from Kyverno. The error names the policy `poc1-verify-demo-app-signature` and says no matching signatures were found. The pod is not created.

**Screenshot:** capture this error for your documentation.

#### Test 2: Signed image must be allowed

```bash
kubectl run poc1-signed-check --image=ghcr.io/sumanthcloudm-sudo/demo-app:poc1-signed
kubectl get pod poc1-signed-check
```

**Expected:** `pod/poc1-signed-check created`, then `STATUS Running` with `READY 1/1`.

**If you see `AlreadyExists`:** an earlier poc1-signed-check pod is still present. Delete it, then run the create command again:

```bash
kubectl delete pod poc1-signed-check
```

---

## Demo Summary

The demo shows two results in one 10-minute run:

| Test | Image | Result |
|------|-------|--------|
| poc1-unsigned-check | `demo-app:unsigned` | Blocked by Kyverno at admission |
| poc1-signed-check | `demo-app:poc1-signed` | Created and Running |

Kyverno checks the image signature against the GitHub workflow identity. A container built and pushed outside the pipeline cannot run in this cluster.

---

## Cleanup

When the demo is finished, remove the test pods and the cluster:

```bash
kubectl delete pod poc1-signed-check --ignore-not-found
kubectl delete pod poc1-unsigned-check --ignore-not-found
kind delete cluster --name poc1
```
