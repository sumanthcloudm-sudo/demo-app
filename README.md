# Container signing and Argo CD on kind

GitHub Actions signs the Java app image with Cosign. On the local kind cluster, Kyverno admits this app only when its image was signed by this repository’s workflow on `main`.

Run the commands from the repository root in Bash or WSL with Docker running and Git, Cosign, kind, kubectl, and Helm installed. The GHCR package must be readable by the cluster.

**Using the existing POC 1 cluster?** Start with [Argo CD inside the kind cluster](#argo-cd-inside-the-kind-cluster). For a fresh laptop, complete the signing and Kyverno steps below first.

## 1. Build and push the unsigned image from your laptop

At the Docker login prompt, enter a GitHub personal access token (classic) with `write:packages`.

```bash
docker login ghcr.io -u sumanthcloudm-sudo
docker build -t demo-app:unsigned .
docker tag demo-app:unsigned ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
docker push ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

## 2. Push to main and verify the signed image

With a new commit on local `main`, push it to trigger the [signing workflow](.github/workflows/build-and-sign.yml).

```bash
git push origin main
```

The runner installs Cosign, builds and pushes `demo-app:signed`, then signs and verifies the image digest using GitHub OIDC. After the [workflow run](https://github.com/sumanthcloudm-sudo/demo-app/actions/workflows/build-and-sign.yml) succeeds, verify the published image from your laptop.

```bash
cosign verify \
  --certificate-identity="https://github.com/sumanthcloudm-sudo/demo-app/.github/workflows/build-and-sign.yml@refs/heads/main" \
  --certificate-oidc-issuer="https://token.actions.githubusercontent.com" \
  ghcr.io/sumanthcloudm-sudo/demo-app:signed
```

## 3. Create the local cluster and apply the Kyverno policy

For a fresh cluster, install the Kyverno chart version that supports the repository’s [Enforce policy](policies/verify-image.yaml).

```bash
kind create cluster --name signing-demo --image kindest/node:v1.35.0 --wait 2m
kubectl config use-context kind-signing-demo
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update kyverno
helm install kyverno kyverno/kyverno --version '3.9.x' \
  --namespace kyverno --create-namespace --wait --timeout 5m
kubectl apply -f policies/verify-image.yaml
kubectl wait --for=condition=Ready clusterpolicy/verify-demo-app-signature --timeout=2m
```

### Argo CD inside the kind cluster

For this POC, Argo CD runs in the `argocd` namespace inside the existing `signing-demo` kind cluster.

Argo CD is a GitOps tool that keeps Kubernetes applications in sync with the configuration stored in Git. In this cluster, its seven components are the API server, repository server, application controller, ApplicationSet controller, notifications controller, Dex server, and Redis.

**1. Install Argo CD** in the existing `signing-demo` cluster.

```bash
kubectl config use-context kind-signing-demo
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.4/manifests/install.yaml
```

**2. Check that Argo CD is running.**

```bash
kubectl get pods -n argocd
```

Wait until each pod shows `Running` and all its containers are ready (for example, `1/1`).

## 4. Demonstrate both admission decisions

If you rehearsed on this cluster, clear the two demo names before the screen-share with `kubectl --context kind-signing-demo delete pod test-bad test-good --ignore-not-found`.

**Unsigned image.** Run this command and capture the Kyverno denial showing the signature check failed.

```bash
kubectl run test-bad --image=ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

**Signed image.** Run these commands and show the final row with `test-good`, `1/1`, and `Running`.

```bash
kubectl run test-good --image=ghcr.io/sumanthcloudm-sudo/demo-app:signed
kubectl wait --for=condition=Ready pod/test-good --timeout=2m
kubectl get pod test-good
```
