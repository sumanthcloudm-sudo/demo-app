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

## 6. Step 4 — Test & prepare the Day 5 demo

This step demonstrates the two required behaviours: create a preview environment for an open PR labelled `preview`, then automatically clean it up after the PR is closed.

### Before starting

- The existing kind cluster is running and kubectl context is `kind-signing-demo`.
- Argo CD and the ApplicationSet are installed.
- The `github-pr-token` Secret exists in namespace `argocd` and allows the ApplicationSet to read PR metadata.
- Git and GitHub CLI are authenticated. The script uses GitHub CLI to find PRs and Git credentials to push to `main`.
- Run the script from the repository root in a compatible Bash terminal (for example, Git Bash on Windows with `powershell.exe` available).
- Switch to `main` and review `git status --short` before running it.

### Test 1 — Create a preview environment

**1. Create and label a Pull Request in GitHub**

Create a feature branch, make a change, commit it and push the branch to GitHub. Open a Pull Request with `main` as the base branch, then add the exact `preview` label.

**2. Run the single command**

Return to the repository root and switch to the `main` branch. The helper requires `main` because it updates and pushes the staging manifest:

```bash
git switch main
```

Now run this one command:

```bash
bash preview.sh
```

**You do not need to enter the PR number.** The script automatically checks GitHub for open Pull Requests with the `preview` label and selects the highest-numbered matching PR (normally the newest PR). It then uses that PR number for the preview Application and namespace.

**3. What the script does automatically**

1. Confirms the current branch is `main` and pulls the latest `origin/main`.
2. Uses GitHub CLI to find open PRs with the exact `preview` label and automatically selects the highest-numbered one.
3. For example, if PR #123 is the highest-numbered eligible PR, it selects Application `demo-app-pr-123` and namespace `pr-123`.
4. Counts all open preview-labelled PRs and updates `spec.replicas` in `deploy/staging/deployment.yaml` to that count.
5. Stages tracked changes with `git add -u`, commits if there are staged changes, and pushes to `origin main`.
6. Waits for the generated Argo CD Application and namespace to appear.
7. Requests an Argo CD refresh and checks that the preview Deployment has the expected source commit annotation and replica count.
8. Waits for the Deployment rollout, lists resources in the preview namespace, and opens the matching Argo CD dashboard page through a temporary port-forward.

ApplicationSet discovers the labelled PR and generates its Argo CD Application. Argo CD then creates the `pr-<number>` namespace and deploys the configured manifests there. The script automates PR selection, the GitOps update, readiness checks and dashboard opening.

**Example:** If PR #123 is the highest-numbered open PR with the `preview` label, simply run `bash preview.sh`. The script automatically selects PR #123, checks Application `demo-app-pr-123` and namespace `pr-123`, and reports success after the expected source revision and replica count are observed and the rollout completes. No PR number is required in the command.


**Important source limitation:** The current ApplicationSet template uses `targetRevision: main` and `path: deploy/staging`. The preview has its own namespace, but it deploys the manifests from `main`, not the PR's feature branch.

**Important safety note:** The script changes the replica count in the tracked staging manifest. Because it runs `git add -u`, it can stage all modified tracked files, not just that manifest, then commit and push them to shared `main`. Before running, make sure `git status --short` shows no unrelated changes. The script requires permission to push to `main`; branch protection may require a different reviewed workflow.

**Verify Test 1**

Replace `123` with the real PR number:

```bash
kubectl get application demo-app-pr-123 -n argocd
kubectl get namespace pr-123
kubectl get deployment demo-app -n pr-123
kubectl get pods -n pr-123
kubectl rollout status deployment/demo-app -n pr-123 --timeout=300s
```

Confirm the Application is `Synced` and `Healthy`, the namespace exists, and the Deployment/Pods are ready. Do not report success until you have checked the actual output.

### Test 2 — Automatic cleanup after closing the Pull Request

1. Return to the same PR in GitHub and select **Close pull request**. You do not need to merge it.
2. Do not run `kubectl delete` and do not manually delete the Application or namespace.
3. ApplicationSet polls GitHub (configured interval: 60 seconds). Once the closed PR is no longer in the generator's results, ApplicationSet removes its generated Application. Argo CD's Application finalizer then removes the resources managed by that Application, including the tracked preview namespace, subject to normal controller deletion policy.
4. Wait for cleanup to finish, then verify:

```bash
kubectl get application demo-app-pr-123 -n argocd
kubectl get namespace pr-123
```

After cleanup is complete, both commands should report `NotFound`. If the namespace says `Terminating`, deletion has started but is not finished. Allow time for finalizers; if it remains stuck, inspect the Application/ApplicationSet conditions and namespace events. Do not manually delete resources during this test, because that would not demonstrate automatic cleanup.

**What to show the manager:** show the open PR and its `preview` label, run the one command, show the generated Application and `pr-123` namespace, then close that same PR and show that the Application and namespace disappear automatically.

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
