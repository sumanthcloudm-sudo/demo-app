# Container image signing demo

This Java app demonstrates how Kubernetes decides whether to admit a Pod. GitHub Actions signs the app image with Cosign. Kyverno checks that the signature came from this repository’s build workflow on `main`.

Run the commands from the repository root in a WSL or Bash terminal. For a fresh setup, have Docker running and install kind, kubectl, Helm, and Cosign 3.x. If the images, cluster, and policy are already in place, go straight to Step 4.

## 1. Build and push the unsigned image from the laptop

Sign in to GitHub Container Registry (GHCR) with a token that has `write:packages` access. Enter it at Docker’s password prompt.

```bash
docker login ghcr.io -u sumanthcloudm-sudo
docker build -t demo-app:unsigned .
docker tag demo-app:unsigned ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
docker push ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

## 2. Sign the second image with GitHub Actions

A push to `main` starts the [build-and-sign workflow](.github/workflows/build-and-sign.yml). It builds the [Dockerfile](Dockerfile), pushes the `signed` tag to GHCR, and uses GitHub’s OpenID Connect (OIDC) identity to sign and verify the image by digest. Open the [workflow runs](https://github.com/sumanthcloudm-sudo/demo-app/actions/workflows/build-and-sign.yml) and select a successful run to show the signing and verification logs.

To verify the published image from the laptop, run the following command.

```bash
cosign verify \
  --certificate-identity='https://github.com/sumanthcloudm-sudo/demo-app/.github/workflows/build-and-sign.yml@refs/heads/main' \
  --certificate-oidc-issuer='https://token.actions.githubusercontent.com' \
  ghcr.io/sumanthcloudm-sudo/demo-app:signed
```

## 3. Set up the local cluster and enforce the policy

For a fresh cluster, use the following setup. The Helm version range selects Kyverno 1.19, which enforces the `ClusterPolicy` API used in this repository. If you already have a kind cluster with Kyverno running, skip this first block. [Kyverno version details](https://kyverno.io/docs/installation/upgrading/)

```bash
kind create cluster --name signing-demo --image kindest/node:v1.35.0 --wait 2m
helm repo add kyverno https://kyverno.github.io/kyverno/
helm repo update kyverno
helm install kyverno kyverno/kyverno --version '3.9.x' \
  --namespace kyverno --create-namespace --wait --timeout 5m
```

Check that the active context is your local kind cluster before applying the [signature policy](policies/verify-image.yaml). In the policy, `failureAction: Enforce` blocks images that fail verification. The `keyless.subject` field identifies the workflow allowed to sign them.

```bash
kubectl config current-context
kubectl get nodes
kubectl get pods -n kyverno
kubectl apply -f policies/verify-image.yaml
kubectl wait --for=condition=Ready clusterpolicy/verify-demo-app-signature --timeout=2m
```

## 4. Run the two admission tests

**Test 1 — unsigned image.**

```bash
kubectl run test-bad --image=ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

Expected result — Kyverno denies Pod creation. Capture the command and the denial naming the policy or rule and the signature verification failure. A webhook timeout leaves this test inconclusive.

**Test 2 — signed image.**

```bash
kubectl run test-good --image=ghcr.io/sumanthcloudm-sudo/demo-app:signed
kubectl wait --for=condition=Ready pod/test-good --timeout=2m
kubectl get pod test-good
```

Expected result — the first command prints `pod/test-good created`. Capture the final row showing `test-good`, `1/1`, and `Running`. For a repeat demo, use a fresh Pod name such as `test-good-live` in all three commands.

## 10-minute screen-share

| Time | Show on screen |
| --- | --- |
| 0–2 min | The Dockerfile and a successful GitHub Actions signing run. |
| 2–4 min | The local node, the Kyverno admission controller, and the policy’s `Enforce` and `subject` fields. |
| 4–7 min | Run Test 1. Point to the unsigned tag and read the reason Kyverno denied the request. |
| 7–10 min | Run Test 2. Point to the signed tag, the creation message, and the `Running` Pod. |
