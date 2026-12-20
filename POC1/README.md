# POC 1 — Java Container Signing and Deployment Gate

## Goal

Show that Kyverno rejects an unsigned Java container and admits the same application when its image digest is signed by the approved GitHub Actions workflow using Cosign keyless signing (GitHub OIDC).

This POC is isolated under `POC1/`. It does not edit the existing Java app, POC 2 files, POC 3 files, existing workflow, policy, or deployment manifests.

## POC1 files

- `app/src/main/java/com/demo/DemoApp.java` — standalone Java Hello World HTTP app.
- `Dockerfile` — builds and runs the Java 21 application.
- `kyverno/verify-image-signature.yaml` — Enforce policy trusting only the POC1 workflow identity and POC1 test tags.
- `k8s/test-deployment.yaml` — sample deployment using the POC1 signed tag.
- `.github/workflows/poc1-build-and-sign.yml` — separate workflow in the repository's standard Actions directory.

## Prerequisites

Install and start Docker, Git, kind, kubectl, Helm, and Cosign. The commands below use Bash (Git Bash, Linux, or WSL2). Check:

```bash
docker version
git --version
kind version
kubectl version --client
helm version
cosign version
```

## 1. Clone the repository

```bash
git clone https://github.com/sumanthcloudm-sudo/demo-app.git
cd demo-app
```

## 2. Build and push an unsigned image (Test 1)

Build from the POC1 folder:

```bash
docker build -f POC1/Dockerfile -t ghcr.io/sumanthcloudm-sudo/demo-app:poc1-unsigned POC1
```

Sign in to GHCR with a GitHub Personal Access Token (classic) that has `write:packages`:

```bash
read -rp "GitHub username: " GH_USERNAME
read -rsp "GitHub PAT: " CR_PAT
echo
printf '%s' "$CR_PAT" | docker login ghcr.io -u "$GH_USERNAME" --password-stdin
unset CR_PAT
docker push ghcr.io/sumanthcloudm-sudo/demo-app:poc1-unsigned
```

Do not save the token in this repository. The GHCR package must be pullable by the kind cluster (make it public for this local demo, or configure image pull credentials).

## 3. Run the POC1 GitHub Actions workflow (signed image)

The separate workflow is `.github/workflows/poc1-build-and-sign.yml`.

Push the POC1 files to `main`, or open GitHub → Actions → **POC1 - Build and Sign Java Image** → **Run workflow**. Wait for every step to pass.

The workflow builds `POC1/Dockerfile`, pushes `ghcr.io/sumanthcloudm-sudo/demo-app:poc1-signed`, signs the immutable image digest using GitHub OIDC, and verifies the certificate identity. No long-lived signing key or signing password is stored.

## 4. Create a local Kubernetes cluster

```bash
kind create cluster --name poc1-signing-demo --wait 5m
kubectl config use-context kind-poc1-signing-demo
kubectl get nodes
```

## 5. Install Kyverno

```bash
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update
helm install kyverno kyverno/kyverno --namespace kyverno --create-namespace
kubectl wait --for=condition=Available deployment --all -n kyverno --timeout=180s
kubectl get pods -n kyverno
```

## 6. Apply the POC1 admission policy

```bash
kubectl apply -f POC1/kyverno/verify-image-signature.yaml
kubectl get clusterpolicy poc1-verify-demo-app-signature
kubectl describe clusterpolicy poc1-verify-demo-app-signature
```

The policy is in Enforce mode. It applies to POC1 image tags beginning with `poc1-` and trusts the keyless signature only when the certificate issuer and workflow identity match the POC1 GitHub Actions workflow on `main`.

## 7. Test 1 — unsigned image is rejected

```bash
kubectl run poc1-test-unsigned --image=ghcr.io/sumanthcloudm-sudo/demo-app:poc1-unsigned
```

Expected: the Kubernetes API rejects Pod creation with a Kyverno image-verification error because this tag has no trusted signature.

## 8. Test 2 — signed image is admitted

First confirm the GitHub Actions workflow completed successfully. Then run:

```bash
kubectl run poc1-test-signed --image=ghcr.io/sumanthcloudm-sudo/demo-app:poc1-signed
kubectl get pod poc1-test-signed
kubectl wait --for=condition=Ready pod/poc1-test-signed --timeout=180s
kubectl logs poc1-test-signed
```

Expected: Kyverno admits the Pod because the signed tag resolves to an image digest with a valid signature from the trusted POC1 workflow. The container should become Ready and its logs should show the Java app startup message.

If the Pod is admitted but cannot start, check registry visibility and run `kubectl describe pod poc1-test-signed`. Admission and pulling an image are separate operations.

## 9. Demo evidence

Capture:
1. Successful **POC1 - Build and Sign Java Image** workflow run.
2. Test 1 showing the unsigned image rejected.
3. Test 2 showing the signed image admitted and the Pod Ready.

## 10. Cleanup

```bash
kubectl delete pod poc1-test-unsigned poc1-test-signed --ignore-not-found
kind delete cluster --name poc1-signing-demo
```
