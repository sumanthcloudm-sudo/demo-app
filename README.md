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

## Argo CD inside the kind cluster

POC 2 reuses `signing-demo` from POC 1. Start Docker on your laptop. From the repository root in WSL or Bash, select the cluster and confirm its node is `Ready`.

```bash
kind get clusters
kubectl config use-context kind-signing-demo
kubectl get nodes
kubectl -n argocd get pods
```

If the cluster is new and Argo CD is absent, run this one-time bootstrap. If its pods are already running, go straight to the staging Application.

```bash
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl -n argocd apply --server-side -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.4/manifests/install.yaml
kubectl wait --for=condition=Established crd/applications.argoproj.io crd/applicationsets.argoproj.io --timeout=2m
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=5m
kubectl -n argocd rollout status deployment/argocd-applicationset-controller --timeout=5m
```

### Connect staging to Git

Register the [staging Application](argocd/staging-application.yaml) once from the laptop. Argo CD then pulls the [Deployment and Service](deploy/staging/) from `main`, creates `staging`, and deploys `ghcr.io/sumanthcloudm-sudo/demo-app:signed`. `prune: true` removes resources deleted from Git. `selfHeal: true` corrects live changes that differ from Git. GitHub Actions builds and signs the image. The in-cluster Argo CD controller deploys it.

```bash
kubectl -n argocd apply -f argocd/staging-application.yaml
kubectl -n argocd get application demo-app-staging --watch
```

When the Application shows `Synced` and `Healthy`, press Ctrl+C.

### Live check from one replica to two within three minutes

1. Start with one ready replica. If the [staging Deployment](deploy/staging/deployment.yaml) already requests two, merge a setup PR setting it to one and wait for `1/1`.
2. Before the demo merge, run the watch below. Leave it open while you show the PR changing `replicas: 1` to `replicas: 2` and merge it into `main`.

   ```bash
   kubectl --context kind-signing-demo -n staging get deployment demo-app --watch
   ```

3. Show `READY 2/2`, `UP-TO-DATE 2`, and `AVAILABLE 2`. Press Ctrl+C and run the command below. For the two current pods with `READY=True`, compare the later `READY_SINCE` with the PR’s merge timestamp in the same time zone. The target is 180 seconds or less.

   ```bash
   kubectl -n staging get pods -l app=demo-app \
     -o 'custom-columns=POD:.metadata.name,READY:.status.conditions[?(@.type=="Ready")].status,READY_SINCE:.status.conditions[?(@.type=="Ready")].lastTransitionTime'
   ```

### PR previews for the Day 5 demo

The preview manifests from [PR #10](https://github.com/sumanthcloudm-sudo/demo-app/pull/10/files) were removed in [PR #13](https://github.com/sumanthcloudm-sudo/demo-app/pull/13). The staging Application works independently. To enable previews again, use the setup below before rehearsing the second half of the demo.

<details>
<summary>Configure the preview ApplicationSet on the same cluster</summary>

From a clean checkout, prepare a setup PR with the earlier AppProject and ApplicationSet and a copy of the current signed workload. The ApplicationSet reads `deploy/preview/` at each labeled PR’s head commit.

```bash
git fetch origin main
git switch -c setup/pr-previews origin/main
git restore --source=75c762577a07a031f7bb3f63b43cce1378ef0d57 -- \
  deploy/argocd/preview-project.yaml deploy/argocd/preview-applicationset.yaml
mkdir -p deploy/preview
cp deploy/staging/{deployment,service}.yaml deploy/preview/
git add deploy/argocd/preview-*.yaml deploy/preview/
git commit -m "Configure Argo CD pull request previews"
git push -u origin setup/pr-previews
```

Merge the setup PR into `main`. In GitHub, create the `preview` label if needed. Create a fine-grained personal access token scoped to this repository with **Pull requests: Read-only**. Enter it at the hidden prompt below to store it in the Secret expected by the generator.

```bash
git switch main && git pull --ff-only origin main
kubectl config use-context kind-signing-demo
read -rsp 'GitHub read-only token: ' preview_token && echo
printf '%s' "$preview_token" | kubectl -n argocd create secret generic preview-github-token \
  --from-file=token=/dev/stdin --dry-run=client -o yaml | kubectl apply --server-side -f -
unset preview_token
kubectl -n argocd apply -f deploy/argocd/preview-project.yaml
kubectl -n argocd apply -f deploy/argocd/preview-applicationset.yaml
```

</details>

**Create.** Open a new PR and add `preview`. The generator polls every 60 seconds. Each generated Application owns its own `pr-<number>` namespace using `CreateNamespace=true` and a tracking annotation. Enter the new PR number and check that its namespace exists and the app pod is `Running` and ready.

```bash
read -rp 'Preview PR number: ' pr
kubectl get namespace "pr-$pr"
kubectl -n "pr-$pr" get pods -l app=demo-app
```

**Close.** Close the PR in GitHub and run the following command in the same terminal. Successful deletion confirms Argo CD cleaned up the namespace and its pods.

```bash
kubectl wait --for=delete "namespace/pr-$pr" --timeout=3m
```
