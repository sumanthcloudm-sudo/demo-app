# POC 1: Container Image Signing and Kubernetes Security

## Objective

Demonstrate secure container delivery using GitHub Actions, Cosign keyless signing and Kyverno admission control on a local Kubernetes kind cluster. The sample Java application is published to GitHub Container Registry (GHCR) with two tags:

- `demo-app:unsigned` – built and pushed directly from the developer's laptop.
- `demo-app:signed` – built, published, signed and verified by GitHub Actions.

Kyverno must reject the unsigned image and allow the image signed by the trusted GitHub workflow on `main`. No permanent signing keys are required.

## Prerequisites

- Docker running on the laptop.
- Git, kind, kubectl and Helm installed.
- Bash or Windows Subsystem for Linux (WSL).
- GitHub repository access and permission to publish to GHCR.
- Network access to GHCR and Sigstore services. The cluster must be able to pull the images; if the package is private, arrange authorized registry access before testing.

Run the following commands in order from the repository root. Skip one-time setup that is already completed.

## Step 1 – Create the sample app and push the unsigned image

### Task 1.1 – Clone or update the repository

For a new checkout:

```bash
git clone https://github.com/sumanthcloudm-sudo/demo-app.git
cd demo-app
```

For an existing checkout:

```bash
git switch main
git pull --rebase origin main
```

### Task 1.2 – Review the implementation files

The repository contains a Java 21 sample HTTP application that listens on port 8080 and returns Hello World! The multi-stage Dockerfile compiles the Java source and packages it in a Java runtime image.

| File (click to open) | Purpose |
|---|---|
| [DemoApp.java](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/src/main/java/com/demo/DemoApp.java) | Sample Java application. |
| [Dockerfile](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/Dockerfile) | Build and package the application as a container. |
| [.github/workflows/build-and-sign.yml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/.github/workflows/build-and-sign.yml) | Automated image build, publish, keyless signing and verification. |
| [policies/verify-image.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/policies/verify-image.yaml) | Kyverno policy enforcing trusted signatures. |
| [GitHub Actions workflow runs](https://github.com/sumanthcloudm-sudo/demo-app/actions/workflows/build-and-sign.yml) | Review build, signing and verification results. |
| [GitHub repository](https://github.com/sumanthcloudm-sudo/demo-app) | Complete implementation. |

The existing repository already contains the required files; there is no need to recreate them.

### Task 1.3 – Build and push the unsigned image

**What and why:** Docker packages the sample Java application and its runtime into a portable container image. GHCR stores that image so Kubernetes can retrieve it later. We deliberately publish the unsigned image from the laptop without Cosign signing to provide a negative test case for Kyverno in Step 4.

| Terminology | What it is and why we use it |
|---|---|
| Docker | Tool for building and running container images. |
| Dockerfile | Instructions for compiling and packaging the Java application. |
| Container image | Packaged application, runtime and dependencies that a container runs from. |
| GHCR (GitHub Container Registry) | Registry at `ghcr.io` that stores and distributes container images. |
| PAT (Personal Access Token) | Credential used to authenticate the developer to GHCR for image publishing. |
| Image tag | Readable image reference, such as `:unsigned` or `:signed`; a tag can point to a different digest later. |
| Unsigned image | Image without the required trusted signature; used to prove Kyverno rejects it. |
| Image digest | Content-based identifier, such as `sha256:...`, used to identify the exact image. |

If not already authenticated to GHCR, run `docker login ghcr.io -u sumanthcloudm-sudo` (use your authorized GitHub username) and enter a classic PAT with `write:packages` permission when prompted. Never commit the token to GitHub.

```bash
docker build -t demo-app:unsigned .
docker tag demo-app:unsigned ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
docker push ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

**Command purpose:** `docker build` creates the image from the Dockerfile, `docker tag` assigns its GHCR reference, and `docker push` uploads it to the registry.

**Expected:** The unsigned image is published to GHCR. Do not sign this image. Record its digest for comparison with the signed image.

## Step 2 – Configure automated image signing in GitHub Actions

### Task 2.1 – Trigger the workflow

**What and why:** GitHub Actions is a CI/CD automation service integrated with GitHub. Instead of manually building and signing every release, we define a repeatable workflow that runs when changes reach the trusted `main` branch.

| Terminology | What it is and why we use it |
|---|---|
| Workflow | YAML-defined automation in `.github/workflows/` that describes when and how jobs execute. |
| Trigger | Event that starts a workflow; here a push to main or manual workflow dispatch. |
| Runner | Execution environment that performs the workflow tasks; this workflow uses a GitHub-hosted Ubuntu runner. |
| Job | Group of steps executed by a runner; here `build-sign-verify`. |
| Step | Individual action or command inside a job. |
| Commit SHA | Identifier of the source revision, used to associate the built image with its source code. |

The [build-and-sign.yml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/.github/workflows/build-and-sign.yml) workflow is already configured to run on pushes to `main`.

Merge a code change into `main` using GitHub, or open [Build Sign and Verify Docker Image](https://github.com/sumanthcloudm-sudo/demo-app/actions/workflows/build-and-sign.yml), select **Run workflow**, choose `main` and run it.

### Task 2.2 – Build, publish and sign the image

**What and why:** The runner builds an image, publishes it to GHCR and uses Cosign to create a cryptographic signature tied to the published image digest. Keyless signing uses the GitHub workflow's short-lived identity instead of a permanent private signing key. This gives Kyverno a specific trusted identity to verify before admitting the image.

| Terminology | What it is and why we use it |
|---|---|
| Docker Buildx | Docker build tooling used by the runner to build and publish the image. |
| GITHUB_TOKEN | Automatically supplied workflow credential used to publish packages and update repository contents with the configured permissions. |
| Sigstore | Open-source ecosystem for signing and verifying software artifacts. |
| Cosign | Sigstore tool that signs container images and verifies their signatures. |
| OIDC (OpenID Connect) | Identity protocol through which GitHub supplies a short-lived token identifying the running workflow. |
| Keyless signing | Uses an ephemeral signing key and a short-lived identity certificate rather than maintaining a permanent signing key. |
| Fulcio | Sigstore certificate authority that issues short-lived signing certificates after validating the signing identity. |
| Rekor | Sigstore transparency log that records signing evidence. |
| Signed image | Image whose digest has a cryptographic signature from a signing identity. |
| GitOps manifest | Deployment YAML updated with the verified image digest so Argo CD can deploy it in POC 2. |

The GitHub Actions runner automatically:

1. Checks out the repository and sets up Docker Buildx.
2. Logs in to GHCR using the built-in GITHUB_TOKEN.
3. Installs Cosign using the Sigstore installer.
4. Builds and pushes the image as `ghcr.io/sumanthcloudm-sudo/demo-app:signed` and with the source commit SHA as a tag.
5. Signs the published image digest using GitHub's OIDC identity.
6. Verifies the signature against the trusted workflow identity.
7. Updates the GitOps deployment manifest with the verified digest for POC 2.

The workflow has `id-token: write` and `packages: write` permissions for keyless signing and registry publishing. It also has `contents: write` for the GitOps manifest update. No private signing key is stored in GitHub Secrets.

### Task 2.3 – Verify workflow execution

**What and why:** Signing produces evidence of who signed an image digest. Verification checks that evidence against the expected trusted identity and digest. This prevents the workflow from treating an image as trusted simply because its tag is named `:signed`. The verification identity is also used by Kyverno in Step 3.

| Terminology | What it is and why we use it |
|---|---|
| `cosign sign` | Creates a signature for the published image digest. |
| `cosign verify` | Verifies the signature and the required signing identity for the image. |
| OIDC issuer | Identity provider that issued the workflow's OIDC token; the expected issuer is GitHub Actions. |
| Certificate subject | Expected identity of this repository's signing workflow running on main. |
| Digest verification | Ensures signing evidence corresponds to the exact image content rather than only a mutable tag. |

Open [GitHub Actions](https://github.com/sumanthcloudm-sudo/demo-app/actions/workflows/build-and-sign.yml), select the run and open the `build-sign-verify` job.

Check that **Build and push Docker image**, **Sign Docker image** and **Verify Docker image signature** succeed.

| Verification | Expected identity |
|---|---|
| OIDC issuer | `https://token.actions.githubusercontent.com` |
| Certificate subject | `https://github.com/sumanthcloudm-sudo/demo-app/.github/workflows/build-and-sign.yml@refs/heads/main` |

The exact commands are available in [build-and-sign.yml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/.github/workflows/build-and-sign.yml).

**Important:** The signed and unsigned test images must have different digests. Signing a digest can make any tag referring to that same digest pass signature verification. Compare the unsigned push digest and the signed build digest in GitHub Actions before testing; if they are identical, rebuild a distinct unsigned test image and push it under the unsigned tag.

## Step 3 – Set up local Kubernetes and Kyverno

### Task 3.1 – Create the kind cluster

**What and why:** Kubernetes runs and manages containerized applications. kind (Kubernetes IN Docker) runs Kubernetes nodes as Docker containers, allowing us to test real Kubernetes admission decisions on a laptop without cloud infrastructure.

| Terminology | Purpose in this POC |
|---|---|
| kind cluster | Local Kubernetes environment named `signing-demo`. |
| Node | Machine (a Docker container in kind) that hosts Kubernetes workloads. |
| `kindest/node:v1.35.0` | Node image containing the selected Kubernetes version. |
| kubectl | Command-line tool for interacting with Kubernetes. |
| Context | Selects the target cluster; `kind-signing-demo` ensures commands reach the intended local cluster. |

Check existing clusters:

```bash
kind get clusters
```

If the `signing-demo` cluster does not exist, create it:

```bash
kind create cluster --name signing-demo --image kindest/node:v1.35.0 --wait 2m
```

Select the local cluster and verify its node:

```bash
kubectl config use-context kind-signing-demo
kubectl get nodes
```

**Relationship to Argo CD:** kind provides the local Kubernetes cluster. Argo CD will be installed inside this cluster in Task 3.4 to enable GitOps continuous delivery for POC 2; Kyverno provides image signature enforcement independently.

### Task 3.2 – Install Kyverno

**What and why:** Kyverno is a Kubernetes-native policy engine. Its admission webhook checks requests before Kubernetes accepts resources. In this POC, it acts as the security gatekeeper that blocks demo-app images without a trusted signature.

| Terminology | Purpose in this POC |
|---|---|
| Helm | Kubernetes package manager used to install Kyverno. |
| Helm repository | Location from which Helm downloads the Kyverno chart. |
| Helm chart | Packaged installation templates and configuration for Kubernetes resources. |
| `3.9.x` | Selected Kyverno Helm chart version range. |
| Namespace | Logical grouping of Kubernetes resources; `kyverno` holds the policy engine components. |
| `--wait --timeout 5m` | Waits for installation readiness, up to five minutes. |
| Admission webhook | Allows Kyverno to evaluate Pod requests before they are admitted. |

For a new installation:

```bash
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update kyverno
helm install kyverno kyverno/kyverno --version '3.9.x' --namespace kyverno --create-namespace --wait --timeout 5m
```

Verify that Kyverno is running:

```bash
kubectl get pods -n kyverno
```

### Task 3.3 – Apply the image signature verification policy

**Implementation:** [verify-image.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/policies/verify-image.yaml).

**What and why:** A ClusterPolicy is a cluster-scoped Kyverno policy. This policy defines which demo-app image references are checked and which signing identity is trusted. It enforces the signature requirement before matching Pods are admitted, even if a developer requests a Pod directly with kubectl.

| Terminology | Purpose in this POC |
|---|---|
| ClusterPolicy | Applies policy rules across the cluster, subject to the rule's match criteria. |
| Pod | Smallest deployable Kubernetes workload unit; contains one or more containers. |
| Admission control | Evaluates resource requests before they are accepted by Kubernetes. |
| Image signature | Cryptographic evidence that a trusted identity signed the image digest. |
| Image digest | Immutable content identifier used to verify the exact image rather than trusting a mutable tag. |
| Keyless attestor | Verifies signing evidence against the configured OIDC issuer and certificate subject. |
| Sigstore bundle | Contains signing and verification evidence used by the configured policy. |
| Rekor | Sigstore transparency log used for signing evidence. |
| Enforce mode | Blocks matching requests that fail the policy instead of merely reporting violations. |

```bash
kubectl apply -f policies/verify-image.yaml
kubectl wait --for=condition=Ready clusterpolicy/verify-demo-app-signature --timeout=2m
kubectl get clusterpolicy verify-demo-app-signature
```

The `kubectl apply` command registers the policy, `kubectl wait` waits for its Ready condition (up to two minutes), and `kubectl get clusterpolicy` displays its status.

The ClusterPolicy checks Pod images matching this repository's GHCR image references, including tags and digests.

| Policy setting | Purpose |
|---|---|
| `failureAction: Enforce` | Reject an image that fails signature verification. |
| `required: true` | Require a valid image signature. |
| `mutateDigest: true` | Resolve image tags to immutable digests. |
| `verifyDigest: true` | Verify the image digest. |
| Keyless attestor | Trust only the configured GitHub Actions workflow identity on main and the GitHub OIDC issuer. |

**Expected:** The policy is ready to enforce trusted signatures for the demo-app images. This policy is scoped to the sample application's registry path, not every image in the cluster.

### Task 3.4 – Install Argo CD in kind (Preparation for POC 2)

**What is Argo CD?** Argo CD is a GitOps continuous delivery tool for Kubernetes. It watches deployment manifests in Git, compares them with the resources running in Kubernetes and synchronizes the cluster with the desired configuration.

**Why install Argo CD?** The kind cluster provides the Kubernetes environment, Kyverno enforces image signature security, and Argo CD automates application deployments. Installing Argo CD in the same local cluster prepares the environment for POC 2, where staging and PR previews are managed through Git without GitHub Actions deploying directly to Kubernetes.

**Why Argo CD runs inside kind:** kind creates the Kubernetes cluster but does not provide continuous delivery from Git by itself. Kubernetes runs the workloads; Argo CD runs as a set of Pods inside that cluster (in the `argocd` namespace) and continuously compares the desired configuration in GitHub with the actual resources in Kubernetes. It uses the Kubernetes API to reconcile differences. This is why Argo CD is installed only after the kind cluster is available. It is not another Kubernetes cluster and does not replace kind, kubectl or Kyverno. For this local POC, hosting Argo CD in the same cluster avoids a separate management cluster or cloud service.

**How they work together:** GitHub Actions builds, signs and verifies the image and updates Git → Argo CD reads the deployment configuration from Git and requests changes through the Kubernetes API → Kyverno verifies the applicable image signatures during admission → Kubernetes inside kind runs the admitted Pods. The staging and PR preview configurations are introduced in POC 2.

| Terminology | Purpose |
|---|---|
| kind | Provides the local Kubernetes cluster. |
| Kyverno | Verifies trusted image signatures before matching Pods are admitted. |
| Argo CD | Pulls deployment configuration from Git and reconciles Kubernetes resources. |
| GitOps | Uses Git as the source of truth for application deployment. |
| Application | Connects a Git repository and manifest path to a Kubernetes destination. |
| ApplicationSet | Generates Applications automatically, including PR preview environments. |
| Auto-sync | Applies changes from Git automatically. |
| Pruning | Removes managed resources that are no longer declared in Git. |
| Self-healing | Reconciles live configuration drift back to the desired Git state. |
| argocd namespace | Contains the Argo CD components. |

**Check whether Argo CD is already installed:**

```bash
kubectl config use-context kind-signing-demo
kubectl get pods -n argocd
```

If Argo CD is not installed, run:

```bash
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.4/manifests/install.yaml
```

The first command creates the namespace; the second installs the Argo CD version used in POC 2.

**Verify Argo CD is running:**

```bash
kubectl get pods -n argocd
```

Expected: Argo CD service Pods show Running with all containers Ready (for example, 1/1). Repeat the check if Pods are still starting.

| Argo CD component | Purpose |
|---|---|
| argocd-server | Provides the dashboard and API. |
| argocd-repo-server | Reads Git repositories and prepares deployment manifests. |
| argocd-application-controller | Compares Git configuration with the live cluster and synchronizes Applications. |
| argocd-applicationset-controller | Generates Applications from configured generators and templates. |
| argocd-redis | Caches data used by Argo CD. |
| argocd-dex-server | Supports external identity provider integration. |
| argocd-notifications-controller | Handles configured Application notifications. |

**Note:** Argo CD is not required for the POC 1 unsigned/signed image admission tests. This is a one-time installation in preparation for [POC 2](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/readme1.md), which contains the staging Application, GitOps auto-sync and PR preview configuration. Do not reinstall Argo CD if it is already running.

## Step 4 – Test and prepare the demo

Run the tests after the Kyverno policy is ready. If repeating the demo, remove previous test Pods first:

```bash
kubectl --context kind-signing-demo delete pod test-bad test-good --ignore-not-found
```

### Task 4.1 – Test 1: Unsigned image (Should Fail)

```bash
kubectl run test-bad --image=ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

**Expected:** Kyverno denies admission because the image lacks the required trusted signature. The Pod is not created.

```bash
kubectl get pod test-bad
```

Expected: NotFound. Capture a screenshot of the admission denial in the terminal for the demo.

### Task 4.2 – Test 2: Signed image (Should Pass)

```bash
kubectl run test-good --image=ghcr.io/sumanthcloudm-sudo/demo-app:signed
kubectl wait --for=condition=Ready pod/test-good --timeout=2m
kubectl get pod test-good
```

**Expected:** Kyverno admits the trusted signed image. The Pod reaches Running with READY 1/1. Capture a screenshot showing the running Pod.

### Task 4.3 – Demo evidence

| Evidence | Expected result |
|---|---|
| GitHub Actions signing and verification | Successful workflow steps |
| Unsigned image admission screenshot | Kyverno rejects test-bad |
| Signed image Pod screenshot | test-good Running, READY 1/1 |

Capture actual screenshots during the local demo; no test evidence is implied by the expected results above.

## Implementation status

| Task | Status |
|---|---|
| Sample Java app and Dockerfile | Available in GitHub |
| Unsigned image publishing | Commands documented |
| GitHub Actions keyless signing and verification | Configured in repository |
| kind and Kyverno installation | Commands documented |
| Kyverno Enforce policy | Configured in repository |
| Unsigned image rejection | Local validation and screenshot required |
| Signed image acceptance | Local validation and screenshot required |

The repository implementation has been reviewed. Live cluster test results and screenshots must be confirmed during the demo.

## Next – POC 2

Reuse the existing signing-demo cluster and Kyverno policy for [POC 2: GitOps and Automatic PR Preview Environments](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/readme1.md). Argo CD installation is introduced in Task 3.4 above; staging auto-sync, ApplicationSet and preview automation are covered in that document.
