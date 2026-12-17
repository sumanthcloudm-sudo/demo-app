# POC 1: Container Image Signing and Automated Deployment Gate

## Executive summary

This proof of concept (POC) demonstrates a container supply-chain security control: **Kubernetes admits the application only when its container image has a valid signature from the trusted GitHub Actions workflow.**

GitHub Actions builds the Java application, publishes the image to GitHub Container Registry (GHCR), and signs the immutable image digest using keyless Cosign with GitHub OIDC. Kyverno verifies the signature when Kubernetes receives a Pod request.

**Expected security outcome**
- An unsigned image is rejected by Kyverno.
- An image signed by the approved GitHub Actions workflow is admitted.
- The deployment uses an immutable image digest, not a mutable tag.

> **Evidence status:** Outputs described below are expected results, not captured test evidence. During a live demonstration, show the actual workflow run, image digest, and Kubernetes admission output.

## 1. POC architecture and repository map

| Component | Responsibility |
|---|---|
| Java application and Dockerfile | Provide the sample application and container build |
| GitHub Actions | Build and publish the image to GHCR |
| GitHub OIDC and Cosign | Sign the image digest without a stored long-lived private key |
| Kyverno ClusterPolicy | Verify the trusted issuer and workflow identity at Pod admission |
| Kubernetes Deployment | Ask Kubernetes to run the signed application image |
| Kubernetes Service | Provide a stable in-cluster network endpoint |

**Repository:** [sumanthcloudm-sudo/demo-app](https://github.com/sumanthcloudm-sudo/demo-app)

Key files:
- [Dockerfile](Dockerfile) — builds the Java application image.
- [GitHub Actions workflow](.github/workflows/build-and-sign.yml) — builds, pushes, signs, and verifies the image.
- [Kyverno policy](policies/verify-image.yaml) — enforces the image-signature check.
- [kind cluster configuration](kind-poc3.yaml) — configures the local Kubernetes cluster.
- [Kubernetes Deployment](deploy/staging/deployment.yaml) — defines the application workload.
- [Kubernetes Service](deploy/staging/service.yaml) — exposes the application inside the cluster.
- [Operational scripts](scripts/) — automate cluster creation, Kyverno installation, image build/push, tests, deployment, verification, and cleanup.

The sample HTTP application is \`src/main/java/com/demo/DemoApp.java\` and listens on port 8080.

## 2. Supported operating systems

Choose the installation path for your workstation. **The POC workflow and security tests are the same on every platform; only local installation commands differ.**

| Platform | Terminal | Container runtime |
|---|---|---|
| Windows 10/11 | PowerShell for installation; Git Bash for POC scripts | Docker Desktop with Linux containers |
| Ubuntu | Bash | Docker Engine |
| Other Linux distributions | Bash | Docker Engine or an organization-supported Docker-compatible runtime |
| macOS (Intel or Apple silicon) | Terminal (Zsh or Bash) | Docker Desktop |

### Common prerequisites

Install or make available:
- Git
- Docker Engine or Docker Desktop, running with Linux container support
- kind
- kubectl
- Helm 3
- Cosign
- Java 21 and Maven (used for local version checks; the Docker build compiles the application inside the container)
- Internet access to GitHub, GHCR, Helm chart repositories, and Sigstore services

For Windows/macOS Docker Desktop, enable hardware virtualization where required and wait until the Docker engine is running.

On Linux, the account running the POC must be authorized to access Docker. Depending on local policy, this may require \`sudo\` or membership in the \`docker\` group. Docker group membership grants powerful privileges; follow your organization's security policy.

If the GHCR package is private, the kind cluster must also be able to pull it. Configure package permissions and image-pull access before running the signed deployment.

## 3. Install the tools

The repository's documented tool versions are:

| Tool | Version |
|---|---:|
| kind | v0.31.0 |
| kubectl | v1.35.0 |
| Helm | v3.17.3 |
| Cosign | v3.0.2 |
| Java | 21 |

### 3.1 Windows 10/11 — simple installation

**Step 1 — Install the basic applications**

Open **PowerShell as Administrator**. Run each command separately:

```powershell
winget install --exact --id Git.Git
```

```powershell
winget install --exact --id Docker.DockerDesktop
```

```powershell
winget install --exact --id EclipseAdoptium.Temurin.21.JDK
```

```powershell
winget install --exact --id Apache.Maven
```

**Step 2 — Create a folder for the Kubernetes tools**

Open a normal PowerShell window and run:

```powershell
New-Item -ItemType Directory -Force "$HOME\bin"
```

**Step 3 — Install kind**

Copy and run:

```powershell
Invoke-WebRequest "https://kind.sigs.k8s.io/dl/v0.31.0/kind-windows-amd64" -OutFile "$HOME\bin\kind.exe"
```

**Step 4 — Install kubectl**

```powershell
Invoke-WebRequest "https://dl.k8s.io/release/v1.35.0/bin/windows/amd64/kubectl.exe" -OutFile "$HOME\bin\kubectl.exe"
```

**Step 5 — Install Helm**

Download the ZIP:

```powershell
Invoke-WebRequest "https://get.helm.sh/helm-v3.17.3-windows-amd64.zip" -OutFile "$env:TEMP\helm.zip"
```

Extract it:

```powershell
Expand-Archive -Force "$env:TEMP\helm.zip" "$env:TEMP\helm"
```

Copy Helm into your tools folder:

```powershell
Copy-Item "$env:TEMP\helm\windows-amd64\helm.exe" "$HOME\bin\helm.exe"
```

**Step 6 — Install Cosign**

```powershell
Invoke-WebRequest "https://github.com/sigstore/cosign/releases/download/v3.0.2/cosign-windows-amd64.exe" -OutFile "$HOME\bin\cosign.exe"
```

**Step 7 — Add the tools folder to PATH**

Run this once:

```powershell
$Bin = "$HOME\bin"
$UserPath = [Environment]::GetEnvironmentVariable("Path", "User")
if (($UserPath -split ";") -notcontains $Bin) {
    [Environment]::SetEnvironmentVariable("Path", "$UserPath;$Bin", "User")
}
$env:Path = "$Bin;$env:Path"
```

**Step 8 — Restart and verify**

Close PowerShell, open it again, and start Docker Desktop. Wait until Docker Desktop says the engine is running.

Run these checks one at a time:

```powershell
git --version
```

```powershell
docker version
```

```powershell
kind version
```

```powershell
kubectl version --client
```

```powershell
helm version
```

```powershell
cosign version
```

```powershell
java -version
```

```powershell
mvn -version
```

### 3.2 Ubuntu — easy step-by-step installation

Open **Terminal**. Copy and run each step. When Ubuntu asks for your password after a `sudo` command, type your password and press Enter. The password will not appear on screen.

**Step 1 — Update Ubuntu**

```bash
sudo apt update
```

**Step 2 — Install Git, Java 21, Maven, and download tools**

```bash
sudo apt install -y git curl unzip ca-certificates gnupg openjdk-21-jdk maven
```

**Step 3 — Install Docker**

Copy and run these commands one at a time:

Add Docker's signing key:

```bash
sudo install -m 0755 -d /etc/apt/keyrings
```

```bash
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
```

```bash
sudo chmod a+r /etc/apt/keyrings/docker.asc
```

Add the Docker software source:

```bash
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
```

Install Docker:

```bash
sudo apt update
```

```bash
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
```

Start Docker:

```bash
sudo systemctl enable --now docker
```

**Step 4 — Create a folder for the Kubernetes tools**

```bash
mkdir -p "$HOME/.local/bin"
```

**Step 5 — Install kind**

These download commands automatically select the correct version for Linux x86-64 or ARM64:

```bash
ARCH="$(uname -m)"
```

```bash
if [ "$ARCH" = "x86_64" ]; then TOOL_ARCH=amd64; elif [ "$ARCH" = "aarch64" ]; then TOOL_ARCH=arm64; else echo "Unsupported CPU architecture: $ARCH"; exit 1; fi
```

```bash
curl -fsSLo "$HOME/.local/bin/kind" "https://kind.sigs.k8s.io/dl/v0.31.0/kind-linux-$TOOL_ARCH"
```

**Step 6 — Install kubectl**

```bash
curl -fsSLo "$HOME/.local/bin/kubectl" "https://dl.k8s.io/release/v1.35.0/bin/linux/$TOOL_ARCH/kubectl"
```

**Step 7 — Install Helm**

```bash
curl -fsSLo /tmp/helm.tar.gz "https://get.helm.sh/helm-v3.17.3-linux-$TOOL_ARCH.tar.gz"
```

```bash
tar -xzf /tmp/helm.tar.gz -C /tmp
```

```bash
install "/tmp/linux-$TOOL_ARCH/helm" "$HOME/.local/bin/helm"
```

**Step 8 — Install Cosign**

```bash
curl -fsSLo "$HOME/.local/bin/cosign" "https://github.com/sigstore/cosign/releases/download/v3.0.2/cosign-linux-$TOOL_ARCH"
```

**Step 9 — Make the tools available in Terminal**

```bash
chmod +x "$HOME/.local/bin/kind" "$HOME/.local/bin/kubectl" "$HOME/.local/bin/helm" "$HOME/.local/bin/cosign"
```

```bash
echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$HOME/.bashrc"
```

```bash
export PATH="$HOME/.local/bin:$PATH"
```

**Step 10 — Start and check Docker**

```bash
sudo systemctl start docker
```

```bash
sudo docker info
```

If Docker works only with `sudo`, use `sudo docker` for Docker commands in the POC. Do not change Docker permissions unless your administrator allows it.

### 3.3 Other Linux distributions — Bash

The commands below are for **Fedora**. For Red Hat Enterprise Linux (RHEL), Rocky Linux, or AlmaLinux, package availability and Docker repository setup can differ; follow the Docker installation guide for your exact distribution and version.

**Step 1 — Install Git, Java, Maven, and download tools (Fedora)**

```bash
sudo dnf install -y git curl tar unzip java-21-openjdk-devel maven
```

**Step 2 — Install and start Docker**

Use Docker's official instructions for Fedora to add its package repository, then install Docker Engine. After the repository is configured, run:

```bash
sudo dnf install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
```

```bash
sudo systemctl enable --now docker
```

**Step 3 — Install kind, kubectl, Helm, and Cosign**

Create a folder for the tools:

```bash
mkdir -p "$HOME/.local/bin"
```

Select the correct Linux download for your computer:

```bash
ARCH="$(uname -m)"
```

```bash
if [ "$ARCH" = "x86_64" ]; then TOOL_ARCH=amd64; elif [ "$ARCH" = "aarch64" ]; then TOOL_ARCH=arm64; else echo "Unsupported CPU architecture: $ARCH"; exit 1; fi
```

Install kind:

```bash
curl -fsSLo "$HOME/.local/bin/kind" "https://kind.sigs.k8s.io/dl/v0.31.0/kind-linux-$TOOL_ARCH"
```

Install kubectl:

```bash
curl -fsSLo "$HOME/.local/bin/kubectl" "https://dl.k8s.io/release/v1.35.0/bin/linux/$TOOL_ARCH/kubectl"
```

Download and install Helm:

```bash
curl -fsSLo /tmp/helm.tar.gz "https://get.helm.sh/helm-v3.17.3-linux-$TOOL_ARCH.tar.gz"
```

```bash
tar -xzf /tmp/helm.tar.gz -C /tmp
```

```bash
install "/tmp/linux-$TOOL_ARCH/helm" "$HOME/.local/bin/helm"
```

Install Cosign:

```bash
curl -fsSLo "$HOME/.local/bin/cosign" "https://github.com/sigstore/cosign/releases/download/v3.0.2/cosign-linux-$TOOL_ARCH"
```

Add the tools to your PATH:

```bash
chmod +x "$HOME/.local/bin/kind" "$HOME/.local/bin/kubectl" "$HOME/.local/bin/helm" "$HOME/.local/bin/cosign"
```

```bash
echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$HOME/.bashrc"
```

```bash
export PATH="$HOME/.local/bin:$PATH"
```

Start Docker and check that it is running:

```bash
sudo systemctl start docker
```

```bash
sudo docker info
```

If you use a Linux distribution other than Ubuntu or Fedora, install Git, Java 21, Maven, and Docker using that distribution's package manager and official Docker instructions. The kind, kubectl, Helm, and Cosign Linux download steps above also apply to x86-64 and ARM64.

### 3.4 macOS — easy step-by-step installation

Open **Terminal**. If Homebrew is not installed, first install it by following the instructions at [brew.sh](https://brew.sh/).

**Step 1 — Update Homebrew**

```bash
brew update
```

**Step 2 — Install Git, kind, kubectl, Helm, Cosign, Java 21, and Maven**

```bash
brew install git kind kubectl helm cosign openjdk@21 maven
```

**Step 3 — Install Docker Desktop**

```bash
brew install --cask docker
```

After installation, open **Docker Desktop** from Applications and wait until Docker says it is running.

**Step 4 — Select Java 21**

```bash
export JAVA_HOME="$(/usr/libexec/java_home -v 21)"
```

```bash
export PATH="$JAVA_HOME/bin:$PATH"
```

To make the Java setting permanent in the default macOS Zsh terminal, add it to your shell profile:

```bash
echo 'export JAVA_HOME="$(/usr/libexec/java_home -v 21)"' >> "$HOME/.zshrc"
```

### 3.5 Check that the tools are installed

Open a new terminal after installation. Run each check separately. Each command should display a version or Docker information.

Check Git:

```bash
git --version
```

Check Docker:

```bash
docker --version
```

```bash
docker info
```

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

Check Cosign:

```bash
cosign version
```

Check Java:

```bash
java -version
```

Check Maven:

```bash
mvn -version
```

**Before continuing:** Docker must be running. The documented versions are kind v0.31.0, kubectl v1.35.0, Helm v3.17.3, Cosign v3.0.2, and Java 21. Package managers may install newer versions; check the output if a version is different.

## 5. Clone the repository

Run in Git Bash on Windows, or Bash/Zsh on Linux and macOS:

\`\`\`bash
git clone https://github.com/sumanthcloudm-sudo/demo-app.git
cd demo-app
\`\`\`

Run all \`bash scripts/...\` commands from this repository root.

## 6. Configure GitHub and GHCR

1. **GitHub Actions:** Ensure Actions are enabled and \`.github/workflows/build-and-sign.yml\` is on \`main\`. The workflow runs on a push to \`main\`; it can also be started from **Actions → Build Sign and Verify Docker Image → Run workflow** if the manual trigger is enabled.
2. **GHCR package:** The image is \`ghcr.io/sumanthcloudm-sudo/demo-app\`. The workflow publishes using the repository-provided \`GITHUB_TOKEN\`.
3. **Local push authentication:** The unsigned-image test requires an interactive GHCR login using a GitHub token with \`write:packages\`. Never paste a token into a command, commit it, or add it to the README. If the package is private, configure image-pull access for kind.
4. **Workflow permissions:** The workflow uses \`contents: read\`, with job permissions for \`packages: write\` and \`id-token: write\`. Keyless signing does not require a stored private signing key.
5. **Trusted identity:** The expected OIDC issuer is \`https://token.actions.githubusercontent.com\`. The expected certificate identity is \`https://github.com/sumanthcloudm-sudo/demo-app/.github/workflows/build-and-sign.yml@refs/heads/main\`. The Kyverno policy must match these values.

## 7. Run the POC

Complete these steps in order from the repository root. Keep Docker running throughout the test.

### 7.1 Create the local Kubernetes cluster

\`\`\`bash
bash scripts/create-cluster.sh
\`\`\`

The script uses \`kind-poc3.yaml\` and selects the \`kind-signing-demo\` context.

### 7.2 Install Kyverno and the admission policy

\`\`\`bash
bash scripts/install-kyverno.sh
\`\`\`

Wait for Kyverno to become ready before testing image admission.

### 7.3 Authenticate to GHCR

\`\`\`bash
docker login ghcr.io -u YOUR_GITHUB_USERNAME
\`\`\`

Enter the token only when Docker prompts for the password. Do not put it in shell history or source control.

### 7.4 Build and push the unsigned test image

\`\`\`bash
bash scripts/build-push.sh
\`\`\`

The script builds the application image and pushes the \`:unsigned\` tag to GHCR. It displays the registry digest.

### 7.5 Build and sign the trusted image with GitHub Actions

Push the intended source revision to \`main\`, or run the workflow manually if enabled. Wait for the build/push, digest-signing, and signature-verification steps to succeed.

Copy the exact \`sha256:...\` digest shown by the successful workflow. Use that digest in the signed-image tests. The \`:signed\` tag is a convenient registry reference; deployment and admission tests use the immutable digest.

## 8. Security test 1 — unsigned image must be rejected

With Kyverno enforcing the policy, submit an unsigned image:

\`\`\`bash
kubectl run unsigned-test --image=ghcr.io/sumanthcloudm-sudo/demo-app:unsigned --restart=Never
kubectl get pod unsigned-test
\`\`\`

**Expected result:** Kyverno denies the Pod creation request because the image does not have a valid signature from the trusted workflow. The follow-up command should report that the Pod was not found because admission prevented its creation.

The first command returning a non-zero exit code is the expected negative-test result. If the Pod is admitted, stop and check that the ClusterPolicy is ready and enforcing the expected policy.

## 9. Security test 2 — trusted signed image must be admitted

Set the digest copied from the successful GitHub Actions run. Replace the placeholder; do not use a tag or an invented digest.

\`\`\`bash
export IMAGE_DIGEST=sha256:REPLACE_WITH_WORKFLOW_DIGEST

kubectl run signed-test \\
  --image="ghcr.io/sumanthcloudm-sudo/demo-app@\${IMAGE_DIGEST}" \\
  --restart=Never

kubectl wait --for=condition=Ready pod/signed-test --timeout=3m
kubectl get pod signed-test -o wide
kubectl logs signed-test
\`\`\`

**Expected result:** Kyverno admits the Pod, the Pod becomes Ready, and the application log is available. If admission is denied, compare the digest, OIDC issuer, workflow identity, and successful Cosign verification output.

## 10. Verify the cluster, signature, and deployment

Check the active cluster and Kyverno:

\`\`\`bash
kubectl config current-context
kubectl cluster-info
kubectl get nodes
kubectl get pods -n kyverno
kubectl get clusterpolicy verify-demo-app-signature
kubectl get pods -o wide
\`\`\`

Verify the signed digest and certificate identity:

\`\`\`bash
export IMAGE_DIGEST=sha256:REPLACE_WITH_WORKFLOW_DIGEST
bash scripts/verify-signature.sh
\`\`\`

Use the actual Cosign verification output as demonstration evidence. It should identify the trusted certificate identity and OIDC issuer.

Inspect the registry references:

\`\`\`bash
docker buildx imagetools inspect ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
docker buildx imagetools inspect ghcr.io/sumanthcloudm-sudo/demo-app:signed
\`\`\`

Run the admission tests and deploy the digest-pinned workload:

\`\`\`bash
bash scripts/test-admission.sh
IMAGE_DIGEST="$IMAGE_DIGEST" bash scripts/deploy-signed.sh
kubectl get deployment,pods,service -l app=demo-app
\`\`\`

The deployment script applies the Kubernetes Deployment and Service using the supplied image digest and waits for rollout. The Deployment creates application Pods and triggers Kyverno admission checks; the Service provides an in-cluster network endpoint.

## 11. Cleanup

Remove the test resources, Kyverno installation, and local kind cluster:

\`\`\`bash
bash scripts/cleanup.sh
\`\`\`

To remove only the application Deployment and Service while retaining the cluster:

\`\`\`bash
kubectl delete deployment demo-app --ignore-not-found
kubectl delete service demo-app --ignore-not-found
\`\`\`

## 12. Manager demonstration plan (10 minutes)

| Time | What to show | Key message |
|---|---|---|
| 0–1 min | Architecture and repository | The POC prevents untrusted images from running in Kubernetes. |
| 1–2 min | GitHub Actions workflow and GHCR | The image is built and published through CI. |
| 2–3 min | Cosign signing and trusted identity | The workflow signs the immutable image digest using GitHub OIDC. |
| 3–5 min | Unsigned-image test | Kyverno rejects an image without the trusted signature. |
| 5–7 min | Signed-image test | Kyverno admits the image signed by the approved workflow. |
| 7–9 min | Signature verification and Deployment/Service | The digest is verified and the application workload is deployed. |
| 9–10 min | Results and business value | Only images signed by the trusted build workflow pass the admission gate. |

### Presenter command — unsigned image rejection

\`\`\`bash
kubectl run unsigned-test --image=ghcr.io/sumanthcloudm-sudo/demo-app:unsigned --restart=Never
kubectl get pod unsigned-test
\`\`\`

Show the Kyverno denial and confirm Kubernetes did not create the Pod.

### Presenter command — signed image admission

\`\`\`bash
export IMAGE_DIGEST=sha256:REPLACE_WITH_WORKFLOW_DIGEST
kubectl run signed-test --image="ghcr.io/sumanthcloudm-sudo/demo-app@\${IMAGE_DIGEST}" --restart=Never
kubectl wait --for=condition=Ready pod/signed-test --timeout=3m
kubectl get pod signed-test -o wide
kubectl logs signed-test
\`\`\`

Show the actual workflow run, exact digest, admitted Pod, and application log. Clearly distinguish live evidence from expected example output.

## 13. Success criteria and business value

The demonstration is successful when:
- GitHub Actions completes the image build and push.
- Cosign signs and verifies the exact image digest using the expected GitHub OIDC identity.
- Kyverno rejects the unsigned image.
- Kyverno admits the trusted signed image.
- The Kubernetes workload uses the signed digest.
- The application Pod reaches Ready and the Service is created.

**Business value:** This POC adds an automated deployment-time control that helps prevent unsigned or untrusted container images from running in Kubernetes.
