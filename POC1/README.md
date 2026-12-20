# POC 1 — Java Container Signing and Deployment Gate

## Goal

Demonstrate that Kyverno blocks an unsigned Java container image and admits an image signed by the approved GitHub Actions workflow using Cosign keyless signing (GitHub OIDC).

POC1 is kept separate from the existing application and POC2/POC3 files.

## POC1 project structure

```text
POC1/
├── src/main/java/com/demo/DemoApp.java
├── pom.xml
├── Dockerfile
├── kyverno/verify-image-signature.yaml
└── README.md
```

The main POC1 workflow copy is kept at `POC1/.github/workflows/build-and-sign.yml`. GitHub only automatically runs workflows from the repository-root `.github/workflows/` directory, so `.github/workflows/poc1-trigger.yml` is the executable workflow. It contains the POC1 build and signing steps; the nested file is kept inside POC1 as the requested project copy.

## Prerequisites

Install and start Docker, Git, kind, kubectl, and Helm. Java 21 and Maven are needed only if you want to build the application outside Docker. The Dockerfile uses Maven and Java 21 in its build stage.

Check your tools:

```bash
docker version
git --version
kind version
kubectl version --client
helm version
```

## 1. Clone the repository

```bash
git clone https://github.com/sumanthcloudm-sudo/demo-app.git
cd demo-app
```

## 2. Build and push an unsigned image (Test 1)

Build the POC1 Java application from its Maven project:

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

## 3. Build and sign the official image with GitHub Actions

The workflow is `.github/workflows/poc1-trigger.yml`.

Push the POC1 changes to `main`, or open GitHub → Actions → **POC1 - Build and Sign Container** → **Run workflow**. Wait for the workflow to complete successfully.

It builds the image from `POC1/Dockerfile`, pushes `ghcr.io/sumanthcloudm-sudo/demo-app:poc1-signed`, signs the immutable image digest with Cosign using GitHub OIDC, and verifies the workflow identity. No long-lived signing key is stored.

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

## 6. Apply the POC1 signature policy

```bash
kubectl apply -f POC1/kyverno/verify-image-signature.yaml
kubectl get clusterpolicy poc1-verify-demo-app-signature
```

The policy is in Enforce mode. It applies only to POC1 image tags beginning with `poc1-` and trusts signatures from `.github/workflows/poc1-trigger.yml` on the `main` branch.

## 7. Test 1 — unsigned image must be blocked

```bash
kubectl run poc1-test-unsigned --image=ghcr.io/sumanthcloudm-sudo/demo-app:poc1-unsigned
```

Expected result: Kubernetes rejects Pod creation with a Kyverno image-verification error because the unsigned image has no trusted signature.

## 8. Test 2 — signed image must be admitted

First confirm that the GitHub Actions workflow completed successfully. Then run:

```bash
kubectl run poc1-test-signed --image=ghcr.io/sumanthcloudm-sudo/demo-app:poc1-signed
kubectl get pod poc1-test-signed
kubectl wait --for=condition=Ready pod/poc1-test-signed --timeout=180s
kubectl logs poc1-test-signed
```

Expected result: Kyverno admits the Pod because the image has a valid signature from the trusted workflow. The container should become Ready and its logs should show the Java application startup message.

If admission succeeds but the Pod cannot start, check registry visibility and run `kubectl describe pod poc1-test-signed`. Admission and pulling an image are separate operations.

## 9. Demo evidence

Capture:
1. The successful **POC1 - Build and Sign Container** workflow run.
2. Test 1 showing the unsigned image rejected.
3. Test 2 showing the signed image admitted and the Pod Ready.

## 10. Cleanup

```bash
kubectl delete pod poc1-test-unsigned poc1-test-signed --ignore-not-found
kind delete cluster --name poc1-signing-demo
```
