# Container signing and Argo CD on kind

This proof of concept (POC) shows how a local Kubernetes cluster decides which Java app image it can run. You publish one image from your laptop and GitHub Actions signs a second image. When you ask Kubernetes to run them, Kyverno checks who signed each image. It rejects the unsigned image and admits the one signed by this repository’s workflow on `main`.

If you are starting on a fresh laptop, follow the numbered steps. If your POC 1 cluster is already running and you want to install or check Argo CD, start at [Argo CD inside the kind cluster](#argo-cd-inside-the-kind-cluster).

## What runs where

| Tool or term | Where you use it | What it does in this demo |
| --- | --- | --- |
| Docker and the Dockerfile | Laptop and GitHub Actions runner | Docker follows the Dockerfile to package the Java app and its runtime into a container image. |
| GitHub Container Registry (GHCR) | GitHub, at `ghcr.io` | Stores the images. Your laptop and the runner push images here, and Kubernetes pulls them to run the app. |
| GitHub Actions | A runner hosted by GitHub | Runs the repository’s build-and-sign workflow when you push a commit to `main`. |
| Cosign and OpenID Connect (OIDC) | Actions runner for signing, laptop for verification | GitHub uses OIDC to identify the workflow. Cosign signs the image under that identity and lets you verify it later. |
| kind and Kubernetes | Laptop | kind runs a local Kubernetes cluster named `signing-demo`. Kubernetes runs containers in units called pods. |
| kubectl and Helm | Laptop terminal | Use `kubectl` to send requests to the cluster and inspect pods. Use Helm to install Kyverno from a package called a chart. |
| Kyverno | Inside the kind cluster | Checks requests to create pods using this app image. Its admission policy is the rule that decides whether to allow the request. |
| Argo CD | Inside kind, in the `argocd` namespace | Reads the desired deployment from Git and syncs it to Kubernetes. This way of deploying is called GitOps. |

**Tag, digest, and signature.** A tag such as `:signed` is a name that can point to a different image later. A digest such as `sha256:…` identifies specific content. A signature ties that digest to the signer. Kyverno checks the signature and signer identity for the image the tag points to.

## Before you start

Open Bash or WSL in the repository root (the folder containing the Dockerfile). Start Docker and have Git, Cosign, kind, kubectl, and Helm installed. Your GitHub account needs permission to push the image to GHCR, and the cluster needs read access to the package.

## 1. Build and push the unsigned image from your laptop

This image is the first test case. At the login prompt, use a GitHub personal access token (classic) with `write:packages`. Run each line in order to sign in, build the image, give it its GHCR name, and upload it.

```bash
docker login ghcr.io -u sumanthcloudm-sudo
docker build -t demo-app:unsigned .
docker tag demo-app:unsigned ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
docker push ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

**Expected result.** The push prints the digest for `ghcr.io/sumanthcloudm-sudo/demo-app:unsigned`. The two test cases need different digests because signing a digest covers every tag that points to it.

## 2. Push to main and verify the signed image

From your laptop, push a new commit on `main` to start the [signing workflow](.github/workflows/build-and-sign.yml).

```bash
git push origin main
```

The runner builds the Java image, pushes it to GHCR as `:signed`, and signs the digest returned by the push. After the runner verifies the signature, run the command below on your laptop. The certificate identity names the workflow you trust, and the issuer identifies GitHub Actions as the service that authenticated it. [View workflow runs](https://github.com/sumanthcloudm-sudo/demo-app/actions/workflows/build-and-sign.yml).

```bash
cosign verify \
  --certificate-identity="https://github.com/sumanthcloudm-sudo/demo-app/.github/workflows/build-and-sign.yml@refs/heads/main" \
  --certificate-oidc-issuer="https://token.actions.githubusercontent.com" \
  ghcr.io/sumanthcloudm-sudo/demo-app:signed
```

**Expected result.** Cosign exits successfully when the image signature matches the specified workflow identity and issuer.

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

For this POC, Argo CD runs in the `argocd` namespace inside the existing `signing-demo` kind cluster. The staging configuration tells it to read `deploy/staging` on `main` and deploy to the `staging` namespace. [View the staging configuration](argocd/staging-application.yaml).

The seven components in this installation are the API server, repository server, application controller, ApplicationSet controller, notifications controller, Dex server, and Redis.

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
