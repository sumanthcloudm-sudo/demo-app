# POC 1: Container Image Signing and Automated Deployment Gate

A small supply-chain security demo. GitHub Actions builds the Java app, pushes it to GHCR, and uses GitHub OIDC for keyless Cosign signing. Kyverno checks the image signature when Kubernetes receives a Pod request. The expected result is rejection of an unsigned image and admission of an image signed by the trusted workflow.

> **Evidence note:** command output below is representative. No end-to-end run is claimed here. Capture the actual workflow run, digest, and admission output when performing the demo.

## GitHub test repository

- **Repository:** [https://github.com/sumanthcloudm-sudo/demo-app](https://github.com/sumanthcloudm-sudo/demo-app) (origin remote in this checkout)
- **Dockerfile:** [`Dockerfile`](Dockerfile)
- **GitHub Actions workflow:** [`.github/workflows/build-and-sign.yml`](.github/workflows/build-and-sign.yml)
- **Kyverno admission policy:** [`policies/verify-image.yaml`](policies/verify-image.yaml)
- **kind cluster config:** [`kind-poc3.yaml`](kind-poc3.yaml)
- **Kubernetes workload:** [`deploy/staging/deployment.yaml`](deploy/staging/deployment.yaml) and [`deploy/staging/service.yaml`](deploy/staging/service.yaml)
- **Operational scripts:** [`scripts/`](scripts/)

`src/main/java/com/demo/DemoApp.java` is the HTTP sample application (port 8080). The Dockerfile compiles and runs it. GitHub Actions publishes the signed image. The `policies/` directory contains the admission rule; `deploy/` contains the digest-pinned workload; `scripts/` contains setup, build, signing, test, and cleanup commands.

## Step 1 ? Prerequisites

For a fresh Windows 10/11 machine, install:

- PowerShell and Git Bash (Git for Windows supplies Git Bash).
- Docker Desktop, using its Linux container engine.
- Git, kind, kubectl, Helm 3, and Cosign.
- Java 21 and Maven for the requested local version checks. The container build itself compiles with Java in Docker.
- Internet access to GitHub, GHCR, Helm charts, and Sigstore services.

Hardware virtualization must be enabled for Docker Desktop. A private GHCR package also requires image-pull access from kind; ask the repository/package owner to grant access or make the test package public.

## Step 2 ? Installation Commands

Run the Windows commands in **PowerShell**. `winget` may request administrator permission for Docker Desktop and system-wide components; approve the installer prompt. Open a new terminal after installation.

### Windows PowerShell

```powershell
winget install --exact --id Git.Git --accept-package-agreements --accept-source-agreements
winget install --exact --id Docker.DockerDesktop --accept-package-agreements --accept-source-agreements
winget install --exact --id EclipseAdoptium.Temurin.21.JDK --accept-package-agreements --accept-source-agreements
winget install --exact --id Apache.Maven --accept-package-agreements --accept-source-agreements

$Bin = Join-Path $HOME 'bin'
New-Item -ItemType Directory -Force $Bin | Out-Null
Invoke-WebRequest https://kind.sigs.k8s.io/dl/v0.31.0/kind-windows-amd64 -OutFile "$Bin\kind.exe"
Invoke-WebRequest https://dl.k8s.io/release/v1.35.0/bin/windows/amd64/kubectl.exe -OutFile "$Bin\kubectl.exe"
$HelmZip = "$env:TEMP\helm-v3.17.3-windows-amd64.zip"
Invoke-WebRequest https://get.helm.sh/helm-v3.17.3-windows-amd64.zip -OutFile $HelmZip
Expand-Archive -Force $HelmZip "$env:TEMP\helm-install"
Copy-Item "$env:TEMP\helm-install\windows-amd64\helm.exe" "$Bin\helm.exe"
Invoke-WebRequest https://github.com/sigstore/cosign/releases/download/v3.0.2/cosign-windows-amd64.exe -OutFile "$Bin\cosign.exe"
$UserPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if (($UserPath -split ';') -notcontains $Bin) {
  [Environment]::SetEnvironmentVariable('Path', (($UserPath.TrimEnd(';') + ";$Bin").TrimStart(';')), 'User')
}
$env:Path = "$Bin;$env:Path"
```

Launch Docker Desktop and wait for it to finish starting before continuing.

### Git Bash

On a fresh machine, first run this Git for Windows install command in PowerShell, then open Git Bash from the Start menu. From Git Bash, install Docker Desktop, Java, Maven, and the four POC command-line tools. Docker Desktop may request administrator approval.

```powershell
winget install --exact --id Git.Git --accept-package-agreements --accept-source-agreements
```

```bash
powershell.exe -NoProfile -Command 'winget install --exact --id Docker.DockerDesktop --accept-package-agreements --accept-source-agreements'
powershell.exe -NoProfile -Command 'winget install --exact --id EclipseAdoptium.Temurin.21.JDK --accept-package-agreements --accept-source-agreements'
powershell.exe -NoProfile -Command 'winget install --exact --id Apache.Maven --accept-package-agreements --accept-source-agreements'

mkdir -p "$HOME/bin"
curl -fsSL https://kind.sigs.k8s.io/dl/v0.31.0/kind-windows-amd64 -o "$HOME/bin/kind.exe"
curl -fsSL https://dl.k8s.io/release/v1.35.0/bin/windows/amd64/kubectl.exe -o "$HOME/bin/kubectl.exe"
curl -fsSL https://get.helm.sh/helm-v3.17.3-windows-amd64.zip -o "$TEMP/helm.zip"
unzip -oq "$TEMP/helm.zip" -d "$TEMP/helm-install"
cp "$TEMP/helm-install/windows-amd64/helm.exe" "$HOME/bin/helm.exe"
curl -fsSL https://github.com/sigstore/cosign/releases/download/v3.0.2/cosign-windows-amd64.exe -o "$HOME/bin/cosign.exe"
WIN_BIN="$(cygpath -w "$HOME/bin")"
powershell.exe -NoProfile -Command "\$b='$WIN_BIN'; \$p=[Environment]::GetEnvironmentVariable('Path','User'); if ((\$p -split ';') -notcontains \$b) {[Environment]::SetEnvironmentVariable('Path', ((\$p.TrimEnd(';') + ';' + \$b).TrimStart(';')), 'User')}"
export PATH="$HOME/bin:$PATH"
```

Launch Docker Desktop from the Start menu. These commands install Windows tools; run them in Git Bash, not WSL. They use the project?s tool versions: kind v0.31.0, kubectl v1.35.0, Helm v3.17.3, Cosign v3.0.2.

## Step 3 ? Version Verification

Start Docker Desktop first. Run these commands in PowerShell or Git Bash:

```text
git --version
docker --version
docker info
kind version
kubectl version --client
helm version
cosign version
java -version
mvn -version
```

Successful examples include `git version 2.x`, `Docker version ...`, `kind v0.31.0`, kubectl `Client Version: v1.35.0`, Helm `Version:"v3.17.3"`, Cosign `GitVersion: v3.0.2`, Java `21...`, and Maven `Apache Maven 3...`. `docker info` must include Server details; a client-only version is not enough. Version strings may include platform-specific details.

## Step 4 ? Clone the Repository

```bash
git clone https://github.com/sumanthcloudm-sudo/demo-app.git
cd demo-app
```

Run later `bash scripts/...` commands from this `demo-app` directory in Git Bash.

## Step 5 ? GitHub Configuration

1. **Repository:** Actions must be enabled and workflow `.github/workflows/build-and-sign.yml` must be on `main`. It runs on a push to `main`, or select **Actions ? Build Sign and Verify Docker Image ? Run workflow** on `main`.
2. **GHCR:** the package is `ghcr.io/sumanthcloudm-sudo/demo-app`. Actions publishes with the repository?s automatically supplied `GITHUB_TOKEN`. For the local unsigned-image push below, authenticate interactively with a GitHub token that has `write:packages`; never paste a token into a command or commit it. If the package is private, ensure the kind node can pull it.
3. **Permissions:** the workflow has `contents: read`; its job grants only `packages: write` and `id-token: write`. No additional Actions secret is needed for signing.
4. **OIDC Cosign:** GitHub?s OIDC token provides a short-lived identity to Cosign; no private signing key is stored. The trusted issuer is `https://token.actions.githubusercontent.com`. The trusted certificate identity is `https://github.com/sumanthcloudm-sudo/demo-app/.github/workflows/build-and-sign.yml@refs/heads/main`. Kyverno policy checks the same values.

## Step 6 ? Execute the POC

Run in order from the repository root. First start Docker Desktop.

1. Create the local Kubernetes cluster and select its context:

   ```bash
   bash scripts/create-cluster.sh
   ```

   This uses `kind-poc3.yaml` and selects `kind-signing-demo`.

2. Install Kyverno and enforce the signature policy:

   ```bash
   bash scripts/install-kyverno.sh
   ```

3. Log in to GHCR for the deliberately unsigned test image. Docker prompts for the token; do not put it in shell history:

   ```bash
   docker login ghcr.io -u YOUR_GITHUB_USERNAME
   ```

4. Build and push the unsigned image:

   ```bash
   bash scripts/build-push.sh
   ```

   The script builds from the repository Dockerfile, pushes `:unsigned`, and displays its registry digest.

5. Trigger the GitHub Actions workflow as described in Step 5. Wait until **Build and push**, **Sign Docker image by digest**, and **Verify Docker image signature** succeed. Copy the `sha256:...` digest from its **Signed image** output into `IMAGE_DIGEST` for the tests. The workflow?s `:signed` tag is a convenience reference; deployments and tests use the digest.

## Step 7 ? Test 1: Unsigned Image

With the cluster and policy ready, run the same Pod request used by `scripts/test-admission.sh`:

```bash
kubectl run unsigned-test --image=ghcr.io/sumanthcloudm-sudo/demo-app:unsigned --restart=Never
kubectl get pod unsigned-test
```

**Expected (illustrative, not captured test output):** the first command exits nonzero with a Kyverno admission denial for missing/invalid image signature. The second should report `Error from server (NotFound)` because Kubernetes did not create the Pod. If a Pod was admitted, stop and check that the ClusterPolicy is Ready and enforcing before proceeding.

The `kubectl run` denial is expected; do not interpret its nonzero exit code as an unexpected shell failure.

## Step 8 ? Test 2: Signed Image

Set the exact digest reported by the successful GitHub Actions run (replace the example value):

```bash
export IMAGE_DIGEST=sha256:REPLACE_WITH_WORKFLOW_DIGEST
kubectl run signed-test --image="ghcr.io/sumanthcloudm-sudo/demo-app@${IMAGE_DIGEST}" --restart=Never
kubectl wait --for=condition=Ready pod/signed-test --timeout=3m
kubectl get pod signed-test -o wide
kubectl logs signed-test
```

**Expected (illustrative):** the run is accepted, `kubectl wait` reports `condition met`, and the Pod becomes `Running`. The app log includes `DemoApp preview test`. If admission rejects it, compare the digest, OIDC issuer, workflow identity, and GitHub Actions verification result.

## Step 9 ? Verification

Run these checks from the repository root:

```bash
kubectl config current-context
kubectl cluster-info
kubectl get nodes
kubectl get pods -n kyverno
kubectl get clusterpolicy verify-demo-app-signature
kubectl get pods -o wide
```

Verify the exact signed image digest and certificate identity with the existing script:

```bash
export IMAGE_DIGEST=sha256:REPLACE_WITH_WORKFLOW_DIGEST
bash scripts/verify-signature.sh
```

Expected Cosign output is a JSON verification result containing the expected certificate identity and issuer. Inspect the registry digest for the unsigned tag with:

```bash
docker buildx imagetools inspect ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

The signed immutable image reference is `ghcr.io/sumanthcloudm-sudo/demo-app@${IMAGE_DIGEST}`. Inspect the signed tag's registry digest, then apply the signed workload manifest:

```bash
docker buildx imagetools inspect ghcr.io/sumanthcloudm-sudo/demo-app:signed
bash scripts/test-admission.sh
IMAGE_DIGEST="$IMAGE_DIGEST" bash scripts/deploy-signed.sh
kubectl get deployment,pods,service -l app=demo-app
```

`test-admission.sh` repeats the unsigned denial and signed Pod acceptance checks. `deploy-signed.sh` applies the Deployment and Service using the supplied digest and waits for rollout.

## Step 10 ? Cleanup

Remove test Pods and the Kyverno installation, then delete the kind cluster:

```bash
bash scripts/cleanup.sh
```

To remove only the app Deployment and Service while keeping the cluster for inspection:

```bash
kubectl delete deployment demo-app --ignore-not-found
kubectl delete service demo-app --ignore-not-found
```

## 10-Minute POC Demo

| Time | Demonstration |
|---|---|
| 0?1 min | Explain architecture and objective: Actions signs an immutable image digest; Kyverno gates Pod admission. |
| 1?2 min | Show the repository, `Dockerfile`, workflow YAML, policy YAML, and deployment manifest. |
| 2?3 min | Show the installed tools and successful version checks from Step 3. |
| 3?5 min | Run Test 1 and show Kyverno?s denial plus the Pod `NotFound` check. |
| 5?7 min | Run Test 2 with the digest from Actions and show the accepted Ready Pod and logs. |
| 7?9 min | Show Kyverno Pods and ClusterPolicy, then Cosign digest verification. |
| 9?10 min | Summarize the observed outcomes and business benefit: deploy only the trusted workflow?s signed image. |

### Presenter commands: Test 1 ? unsigned image rejected

```bash
kubectl run unsigned-test --image=ghcr.io/sumanthcloudm-sudo/demo-app:unsigned --restart=Never
kubectl get pod unsigned-test
```

Show the admission error from Kyverno and the resulting `NotFound`. This is the expected negative test result.

### Presenter commands: Test 2 ? signed image accepted

```bash
export IMAGE_DIGEST=sha256:REPLACE_WITH_WORKFLOW_DIGEST
kubectl run signed-test --image="ghcr.io/sumanthcloudm-sudo/demo-app@${IMAGE_DIGEST}" --restart=Never
kubectl wait --for=condition=Ready pod/signed-test --timeout=3m
kubectl get pod signed-test -o wide
kubectl logs signed-test
```

Show the workflow digest, the Pod in `Running` state, and its application log. Use the actual digest and observed output during the screen share; the examples in this README are expected behavior, not recorded evidence.
