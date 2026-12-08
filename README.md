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

Argo CD runs in the `argocd` namespace of the existing `signing-demo` kind cluster. It manages the `demo-app-staging` application, which deploys to the `staging` namespace.

**Observed on 7 December 2026.** All seven Argo CD pods showed `1/1` ready and `Running`. The `demo-app-staging` application showed `Synced` and `Healthy`.

#### Check the existing installation

From Bash or WSL, select the demo cluster and list its Argo CD pods.

```bash
kubectl config use-context kind-signing-demo
kubectl get pods -n argocd
```

Read one row per pod. For this installation, seven pod rows were present during the check.

| Column | How to read it |
| --- | --- |
| `READY` | `1/1` means the pod’s one container is ready. |
| `STATUS` | `Running` means the pod is running. Check `READY` as well. |
| `RESTARTS` | Shows how many times containers in the pod have restarted. |
| `AGE` | Shows the time since the pod was created, including startup time. |

Run the pod command once for a snapshot. If pods are still starting, watch for changes with `kubectl get pods -n argocd -w`. Press `Ctrl+C` to stop watching.

To check the staging application from the same context, list the Argo CD applications.

```bash
kubectl get applications.argoproj.io -n argocd
```

Find `demo-app-staging`. `Synced` means the resources match the desired configuration in Git. `Healthy` means Argo CD reports the application’s resources are healthy.

#### Install Argo CD when setting up the cluster

On a fresh `signing-demo` cluster, select the context as shown above. Prepare the namespace and apply the versioned Argo CD install manifest.

```bash
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl -n argocd apply --server-side -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.4/manifests/install.yaml
```

Run `kubectl get pods -n argocd` to check startup. The staging application appears in the application list after its Argo CD Application has been configured.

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
