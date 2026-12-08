# Container signing and Argo CD on kind

This proof of concept (POC) shows how a local Kubernetes cluster decides which Java app image it can run. You publish one image from your laptop and GitHub Actions signs a second image. When you ask Kubernetes to run them, Kyverno checks who signed each image. It rejects the unsigned image and admits the one signed by this repository’s workflow on `main`.

If you are starting on a fresh laptop, follow the numbered steps. If your POC 1 cluster is already running and you want to install or check Argo CD, start at [Argo CD inside the kind cluster](#argo-cd-inside-the-kind-cluster).

## What runs where
### Build, publish, and sign the image

| Tool | What it is | Where and why this POC uses it |
| --- | --- | --- |
| Git | A tool that records changes to files. | Git tracks the commit that triggered the build. Merging a pull request on GitHub updates `main` and starts the signing workflow. |
| GitHub | The service that hosts this Git repository. | It keeps the Java code, build instructions, signing workflow, and Kubernetes configuration together so the team can review changes. |
| Docker | Software for building images and running containers. | On your laptop it builds the unsigned image and runs the kind cluster. On the GitHub runner it builds the image that will be signed. |
| Dockerfile | A file of build instructions that Docker follows. | The [Dockerfile](Dockerfile) compiles the Java app and packages it with the Java runtime so the image can run in Kubernetes. |
| GitHub Container Registry (GHCR) | A service for storing and downloading container images. | Your laptop and the workflow upload images to `ghcr.io`. The cluster downloads the image requested for each test. |
| GitHub Actions | GitHub’s service for automating tasks. | A **workflow** is the set of instructions. A **runner** is the machine that executes them. The signing policy trusts this repository’s workflow on `main`. |
| Cosign | A tool that creates and verifies digital signatures. | The GitHub runner uses Cosign to sign the published image digest and verify that signature in the same job. |
| OpenID Connect (OIDC) | A standard for proving identity using a token. | GitHub gives the running job a short-lived identity token. Cosign uses that identity during signing, so the team can verify the signer without maintaining a permanent signing key. |

### Run the app and check its signature

| Tool | What it is | Where and why this POC uses it |
| --- | --- | --- |
| Kubernetes | A system for running applications in containers. | It runs the Java app in a **pod**, the unit Kubernetes creates when you run `kubectl run`. |
| kind (Kubernetes in Docker) | A tool that creates a Kubernetes cluster using containers as its nodes. | It creates `signing-demo` on your laptop so you can test real Kubernetes admission decisions locally. |
| kubectl | The command-line client for Kubernetes. | From your terminal, you select the cluster, install resources, request test pods, and check whether those pods are running. |
| Helm | A Kubernetes package manager. A **chart** is one of its installable packages. | The `helm install` command installs the Kyverno components together in the cluster. |
| Kyverno | A policy engine that checks requests sent to Kubernetes. | Inside `signing-demo`, it verifies the signature on this app’s image before Kubernetes creates the pod. This enforces the signing rule even when someone runs `kubectl` directly. |
| Argo CD | A deployment tool that follows configuration stored in Git. | Inside `signing-demo`, it reads the staging files and updates the app to match. This use of Git to manage deployments is called **GitOps**. |

### Terms you will see in the commands

| Term | Meaning | Why it matters here |
| --- | --- | --- |
| Repository, commit, and branch | A repository holds files and their history. A commit records a change. A branch such as `main` tracks a line of commits. | The workflow builds the committed code. The signing policy checks that the signer is the approved workflow on `main`. |
| Image and container | An image packages the app and its dependencies. A container is a running instance of that image. | Docker builds the image once. Kubernetes uses it to start the Java app inside a pod. |
| Tag | A readable name for an image, such as `:unsigned` or `:signed`. | You use tags to request the two test cases. A tag can move to another image, so its name alone proves nothing about who signed it. |
| Digest | A content identifier such as `sha256:…`. | The workflow signs the digest, tying the signature to the exact image content that Kyverno checks. |
| Signature | Cryptographic evidence a verifier can check against the image digest and signer identity. | It lets Kyverno decide whether the approved workflow signed this particular image. |
| Personal access token (PAT) | A credential you create for your own GitHub account. | At `docker login`, it authorizes your laptop to push the unsigned image to GHCR. The workflow gets its signing identity separately through OIDC. |
| Certificate identity and OIDC issuer | The identity names the signer. The issuer names the service that authenticated it. | The runner’s `cosign verify` command requires this repository’s workflow on `main` and GitHub Actions as the identity provider. |
| Cluster and context | A cluster is the Kubernetes environment. A context is the connection setting `kubectl` uses to select it. | `kind-signing-demo` directs your commands to the local cluster named `signing-demo`. |
| Namespace | A named area for resources inside a cluster. | `argocd` holds the Argo CD services. `staging` holds the deployed test app. Selecting `-n argocd` lists Argo CD’s pods. |
| Manifest | A file, usually written in YAML, that describes a Kubernetes resource. | The policy manifest defines the signing rule. The manifests in `deploy/staging` tell Argo CD how the app should run. |
| Admission and enforcement | Admission is the check before Kubernetes accepts a request. Enforcement means a failed check blocks the request. | The Kyverno `ClusterPolicy` applies the rule to pods that use this repository’s image. An unsigned image is denied before the pod starts. |

## Before you start

Use GitHub in your browser for Step 2. For Steps 1, 3, and 4, open Bash or Windows Subsystem for Linux (WSL) in the repository root, the folder containing the Dockerfile. Start Docker and have Git, kind, kubectl, and Helm installed on your laptop. Your GitHub account needs permission to push the image to GHCR, and the cluster needs read access to the package.

## 1. Build and push the unsigned image from your laptop

This image is the first test case. At the login prompt, use a GitHub personal access token (classic) with `write:packages`. Run each line in order to sign in, build the image, give it its GHCR name, and upload it.

```bash
docker login ghcr.io -u sumanthcloudm-sudo
docker build -t demo-app:unsigned .
docker tag demo-app:unsigned ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
docker push ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

**Expected result.** The push prints the digest for `ghcr.io/sumanthcloudm-sudo/demo-app:unsigned`. The two test cases need different digests because signing a digest covers every tag that points to it.

## 2. Build, sign, and verify the image in GitHub Actions

**Start on GitHub.** Merge a code change into `main` using the repository’s pull request page. The update to `main` automatically starts **Build Sign and Verify Docker Image**. To repeat the demo from the browser, open the same workflow, click **Run workflow**, select `main`, and confirm. [Open the signing workflow in Actions](https://github.com/sumanthcloudm-sudo/demo-app/actions/workflows/build-and-sign.yml).

**What the GitHub runner does**

1. Checks out the code, prepares Docker, and logs in to GHCR with the built-in `GITHUB_TOKEN`.
2. Installs Cosign, builds the Java image, and publishes it as `ghcr.io/sumanthcloudm-sudo/demo-app:signed`.
3. Signs the published image by its digest with Cosign. GitHub’s short-lived OIDC token identifies the workflow as the signer.
4. Verifies the signature on that same digest. Cosign checks that the signer is `build-and-sign.yml` on `main` in this repository and that the identity came from GitHub Actions.

**Where to see the result.** On the workflow page, open the run for your commit, select the `build-sign-verify` job, and expand **Sign Docker image** and **Verify Docker image signature**. Both steps should show a green check. The workflow file contains the exact signing and verification commands the runner executes. [View build-and-sign.yml](.github/workflows/build-and-sign.yml).

## 3. Create the local cluster and apply the Kyverno policy

For a fresh setup, create the kind cluster and select its **context**, the name kubectl uses to choose which cluster receives your commands. If `signing-demo` already exists, run only the `use-context` line in this block.

```bash
kind create cluster --name signing-demo --image kindest/node:v1.35.0 --wait 2m
kubectl config use-context kind-signing-demo
```

For a new installation, use Helm to install Kyverno in its own **namespace**, a named area for related resources inside the cluster. Then apply the repository’s policy and wait until it is ready. The policy requires images from this app’s GHCR repository to carry a valid signature from the workflow on `main`. [View the policy](policies/verify-image.yaml).

```bash
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update kyverno
helm install kyverno kyverno/kyverno --version '3.9.x' \
  --namespace kyverno --create-namespace --wait --timeout 5m
kubectl apply -f policies/verify-image.yaml
kubectl wait --for=condition=Ready clusterpolicy/verify-demo-app-signature --timeout=2m
```

### Argo CD inside the kind cluster

For this POC, Argo CD runs in the `argocd` namespace inside the existing `signing-demo` kind cluster. An Argo CD **Application** links a Git folder to a destination in Kubernetes. Here, `demo-app-staging` links `deploy/staging` on `main` to the `staging` namespace. [View the staging configuration](argocd/staging-application.yaml).

**What the seven Argo CD pods do.** All seven components run in `argocd`. The pod names printed by `kubectl` start with the names below.

| Pod name prefix | What it is | What it is used for |
| --- | --- | --- |
| `argocd-repo-server` | Repository server | Reads the selected Git revision and prepares the Kubernetes manifests for the staging app. |
| `argocd-application-controller` | Application controller | Compares those manifests with the live cluster and syncs the staging app when they differ. |
| `argocd-server` | API and web server | Lets developers view app health and sync status through the Argo CD web interface or command-line client. |
| `argocd-redis` | In-memory cache | Stores temporary results so Argo CD can reuse them when checking app state. |
| `argocd-applicationset-controller` | Controller for generating Argo CD Applications from a template | Useful when several environments follow one pattern, such as one preview per pull request. The staging app here uses a single Application. |
| `argocd-dex-server` | Sign-in service | Connects Argo CD to an external identity provider when the team enables single sign-on. |
| `argocd-notifications-controller` | Notification service | Sends messages about events such as a failed sync when the team configures a destination and subscription. |

**Install Argo CD** once in the existing cluster. If it is already installed, go directly to the pod check with `kind-signing-demo` selected.

```bash
kubectl config use-context kind-signing-demo
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.4/manifests/install.yaml
```

**Check that Argo CD is running.**

```bash
kubectl get pods -n argocd
```

Each row is one pod. When startup is complete, look for `Running` under `STATUS` and matching numbers under `READY`, such as `1/1`.

## 4. Demonstrate both admission decisions

Run these tests against `kind-signing-demo` after the Kyverno policy is ready. If you are repeating the demo, first remove any pods left from the previous run with `kubectl --context kind-signing-demo delete pod test-bad test-good --ignore-not-found`.

**Unsigned image.** Ask Kubernetes to create a pod named `test-bad`.

```bash
kubectl run test-bad --image=ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

**Expected result.** Kyverno denies the request because it cannot verify a trusted signature for the image. The pod is never created.

**Signed image.** Create `test-good`, wait for it to become ready, and display its status.

```bash
kubectl run test-good --image=ghcr.io/sumanthcloudm-sudo/demo-app:signed
kubectl wait --for=condition=Ready pod/test-good --timeout=2m
kubectl get pod test-good
```

**Expected result.** Kyverno admits the pod after verifying the workflow’s signature. Once the app starts, `kubectl get pod test-good` shows `1/1` ready and `Running`.
