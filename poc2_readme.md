# POC 2 — GitOps Delivery with Argo CD

**Repository:** [demo-app](https://github.com/sumanthcloudm-sudo/demo-app)  
**Branch:** `main`

## 1. Objective

This POC uses Argo CD to deploy Kubernetes manifests from Git and an Argo CD ApplicationSet to create a separate preview namespace for each open GitHub Pull Request (PR) labelled `preview`.

**Submission deliverables**
1. Repository containing the staging manifests and Argo CD configuration.
2. This README with setup and verification commands.
3. A 10-minute demo showing staging auto-sync, PR preview creation, and cleanup after closing the PR.

## 2. Implementation

| File | Purpose |
|---|---|
| [`deploy/staging/deployment.yaml`](deploy/staging/deployment.yaml) | Application Deployment; currently requests 4 replicas and uses a digest-pinned image. |
| [`deploy/staging/service.yaml`](deploy/staging/service.yaml) | Internal ClusterIP Service on port 8080. |
| [`argocd/staging-application.yaml`](argocd/staging-application.yaml) | Argo CD Application watching `main/deploy/staging` and deploying to `staging`. |
| [`argocd/pr-previews.yaml`](argocd/pr-previews.yaml) | ApplicationSet that discovers open PRs labelled `preview`. |
| [`preview.sh`](preview.sh) | Optional helper for selecting and checking a preview PR. |

**How it works:** Git is the desired-state source. Argo CD watches the staging directory and automatically reconciles Kubernetes resources. The ApplicationSet polls GitHub every 60 seconds and creates an Application named `demo-app-pr-<number>` targeting namespace `pr-<number>` for each matching PR. Closing the PR removes it from discovery; Argo CD then cleans up the generated Application and its managed resources through its deletion/finalizer process.

**Important limitation:** The current ApplicationSet uses `targetRevision: main` and `path: deploy/staging`. It creates a separate namespace per eligible PR, but deploys the manifests from `main`, not the PR's feature branch.

## 3. Prerequisites

Use the existing kind cluster created for POC 1. Do not create a second cluster.

Required tools:
- Docker Engine or Docker Desktop
- Git
- kind
- kubectl
- GitHub account access to the repository

Check installations:

```bash
docker version
kind version
kubectl version --client
git --version
```

On Windows, run Kubernetes commands in PowerShell or Git Bash. The optional `preview.sh` script requires Bash, GitHub CLI (`gh`), curl and compatible shell utilities. Check it with:

```bash
bash --version
gh --version
gh auth status
```

Install any missing tools using their official instructions: [Docker](https://docs.docker.com/get-docker/), [Git](https://git-scm.com/downloads), [kind](https://kind.sigs.k8s.io/docs/user/quick-start/), [kubectl](https://kubernetes.io/docs/tasks/tools/), and [GitHub CLI](https://cli.github.com/).

## 4. Install and configure Argo CD

Argo CD runs inside Kubernetes. The `argocd` namespace contains Argo CD components; the application itself is deployed separately to `staging`.

### A. Select and verify the existing cluster

```bash
docker info
kind get clusters
kubectl config get-contexts
kubectl config use-context kind-signing-demo
kubectl config current-context
kubectl get nodes
```

The existing kind cluster is named `signing-demo`; its kubectl context is `kind-signing-demo`. Confirm the node is `Ready`. If the context or cluster is missing, stop and resolve the POC 1 cluster setup; do not create another cluster.

### B. Install Argo CD

Run these commands only if Argo CD is not already installed:

```bash
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side --force-conflicts -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl wait --for=condition=Available deployment --all -n argocd --timeout=5m
```

The first command creates the namespace if needed. The second installs Argo CD's Kubernetes resources from the official manifest. The third waits for Argo CD Deployments to become available. The `stable` URL changes over time; pin a reviewed release for repeatable installations.

### C. Apply the staging Application and PR ApplicationSet

From the repository root, after Argo CD is ready:

```bash
kubectl apply -f argocd/staging-application.yaml
kubectl apply -f argocd/pr-previews.yaml
```

The staging Application watches the public repository's `main` branch and `deploy/staging` folder. Automated sync, pruning and self-healing are enabled; `CreateNamespace=true` allows Argo CD to create `staging`.

### D. Configure the GitHub PR token

The ApplicationSet refers to a Kubernetes Secret named `github-pr-token` in namespace `argocd`, with key `token`. The repository does not contain the Secret or its credential value. Create it securely in the target cluster using a GitHub token with only the read access needed to inspect repository pull requests. Do not commit the token or put it in this README.

Check only whether the Secret exists; do not print its contents:

```bash
kubectl get secret github-pr-token -n argocd
```

The token used by ApplicationSet for PR discovery is separate from Git credentials used to push commits.

## 5. Verify installation and staging

Run:

```bash
kubectl get deployments -n argocd
kubectl get pods -n argocd
kubectl get services -n argocd
kubectl get applications -n argocd
kubectl get application demo-app-staging -n argocd
kubectl get deployment demo-app -n staging -o wide
kubectl get pods -n staging -o wide
kubectl get service demo-app -n staging
```

Check that Argo CD components are available, the staging Application exists, and the Deployment/Pods/Service appear in `staging`. The settled Application status should be `Synced` and `Healthy`; verify actual output rather than assuming success.

## 6. Test 1 — Git commit automatically syncs to staging

1. Open `deploy/staging/deployment.yaml` and make a harmless metadata-only change, such as adding or changing a top-level Deployment annotation. Do not change the image digest or Pod template for this test.
2. Commit and push the change to `main` (or merge a PR into `main`):

```bash
git switch main
git pull --ff-only origin main
git status --short
git diff --check
git add deploy/staging/deployment.yaml
git commit -m "Demo staging Argo CD auto-sync"
git push origin main
```

3. In Argo CD, open **Applications → demo-app-staging** and wait for the Application to become Synced/Healthy.
4. Verify:

```bash
kubectl get application demo-app-staging -n argocd
kubectl get deployment demo-app -n staging
kubectl get pods -n staging
```

Argo CD should apply the committed Git state. Do not use `kubectl apply` or the POC 1 deployment script to deploy the same staging resources; Argo CD is their deployment controller.

## 7. Test 2 — create a PR preview environment

1. Create and push a feature branch with a real commit and open a PR targeting `main`.
2. Add the exact `preview` label to the open PR.
3. Wait for ApplicationSet polling (up to about 60 seconds) and Argo CD reconciliation.
4. Replace `123` below with the actual PR number and verify:

```bash
kubectl get applications -n argocd
kubectl get application demo-app-pr-123 -n argocd
kubectl get namespace pr-123
kubectl get deployment demo-app -n pr-123
kubectl get pods -n pr-123
kubectl rollout status deployment/demo-app -n pr-123 --timeout=300s
```

Expected generated names are `demo-app-pr-123` and `pr-123`. Confirm the Application is Synced/Healthy and the workload is ready before reporting success.

### Optional: preview.sh

The helper script is not required for ApplicationSet discovery. It does not create the PR; create and label the PR in GitHub first. From the repository root, on branch `main`, run:

```bash
gh auth status
git status --short
bash preview.sh
```

Or select a particular eligible PR:

```bash
bash preview.sh 123
```

**Caution:** the checked-in script can change the staging replica count, stage tracked changes with `git add -u`, commit, and push to `main`. Review `git status --short` and the script before running it; unrelated tracked changes could be included. It is an optional helper, not a prerequisite for the PR preview test.

## 8. Test 3 — automatic cleanup after closing the PR

1. Close the same PR in GitHub. Merging is not required.
2. Do not manually delete the Application or namespace.
3. Wait for the next ApplicationSet poll and Argo CD finalizer cleanup.
4. Verify:

```bash
kubectl get application demo-app-pr-123 -n argocd
kubectl get namespace pr-123
```

After cleanup completes, both lookups should return `NotFound`. A namespace in `Terminating` means cleanup has started but is not finished. If resources remain, inspect the ApplicationSet/Application conditions, finalizers and namespace events. Do not manually delete resources during this test, because that would not demonstrate automatic cleanup.

## 9. 10-minute demo and acceptance checklist

| Time | Demonstration |
|---|---|
| 0–2 min | Show repository files, existing kind context, staging Application and PR ApplicationSet. |
| 2–5 min | Commit a harmless change to `main`; show Argo CD syncing it to `staging`. |
| 5–8 min | Open a PR, add `preview`, then show generated Application, namespace and ready workload. |
| 8–9 min | Close the same PR; wait and show the Application and namespace are removed. |
| 9–10 min | Summarize GitOps flow and explain that the current preview template reads from `main`. |

Before the demo, confirm:

- [ ] Staging Deployment and Service manifests are in `deploy/staging/`.
- [ ] Staging Application targets `main/deploy/staging` and namespace `staging`.
- [ ] Automated sync, prune, self-heal and namespace creation are configured.
- [ ] ApplicationSet filters open PRs using the exact `preview` label.
- [ ] The `github-pr-token` Secret is configured securely in namespace `argocd`.
- [ ] A real Git change is observed syncing to staging.
- [ ] A real labelled PR is observed creating its Application and namespace.
- [ ] Closing that PR is observed removing its Application and namespace without manual deletion.

**Evidence note:** Commands and expected states in this README are verification instructions, not proof that tests passed. Capture actual Argo CD status and kubectl output during the demo.
