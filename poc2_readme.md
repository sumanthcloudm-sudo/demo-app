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
| [`preview.sh`](preview.sh) | One-command helper that selects the latest open PR labelled `preview`, updates the staging replica count, waits for its preview to become ready, and opens that preview in Argo CD. |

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
- GitHub CLI (`gh`) is installed and authenticated; Git is authenticated with permission to push to `main`.
- Run the helper from the repository root in a compatible Bash terminal. On Windows, use Git Bash with `powershell.exe` available.
- Switch to `main` and review `git status --short` before running the helper. The script pulls from `origin/main`, edits the staging replica count, and may commit and push that change to `main`.

### Test 1 — Create a preview environment

**Step 1: Open a labelled Pull Request**

1. Create a feature branch, make a small change, commit it, and push the branch to GitHub.
2. Open a Pull Request with `main` as the base branch.
3. Add the exact `preview` label to the open PR.

**Step 2: Run the helper once**

From the repository root, run these commands:

```bash
git switch main
bash preview.sh
```

You do not enter a PR number. The helper asks GitHub for open PRs labelled `preview` and automatically selects the highest-numbered one.

**Example: what you will see**

Assume the PR you just opened is PR #123 and it is the highest-numbered open PR with the `preview` label. The helper selects it automatically. The PR number is then used in the generated preview names:

| Where to look | Automatically generated name |
|---|---|
| GitHub Pull Request | `#123` |
| Argo CD Application | `demo-app-pr-123` |
| Kubernetes namespace | `pr-123` |

**Run this command from the repository root:**

```bash
bash preview.sh
```

The script automatically finds the latest open PR with the exact `preview` label. You do not need to enter the PR number.

You do not type `123), create the namespace, or apply Kubernetes files yourself.

**Step 3: What happens after you run the command**

The helper:
1. Pulls the latest `main) branch.
2. Finds the open PRs carrying the `preview` label and selects the highest PR number.
3. Counts all open PRs carrying that label and sets the staging Deployment's replica count to that number.
4. Commits and pushes the staging manifest change to `main) if the file changed.
5. Waits for the selected PR's Application and namespace to appear and for its Deployment to become ready.
6. Opens the Argo CD dashboard directly on that PR's preview Application.

Separately, the ApplicationSet checks GitHub every 60 seconds. It creates an Argo CD Application and a matching namespace for every open PR with the `preview` label. Argo CD then deploys the configured manifests.

**Step 4: Check the result in Argo CD**

The helper opens the selected preview Application in the Argo CD dashboard. Confirm that it becomes `Synced) and `Healthy), and that the Deployment and pod are ready.

### Test 2 — Automatically clean up the preview

1. Go back to the same PR in GitHub and click **Close pull request**. Do not merge it.
2. Do not run a delete command. Do not manually delete the Application, namespace, Deployment, or pod.
3. Wait for the ApplicationSet's next GitHub check (up to approximately 60 seconds), then allow Argo CD to process the removal.
4. Refresh the Argo CD dashboard. The preview Application for that closed PR should disappear.
5. Argo CD automatically removes the resources managed by that preview Application, including the preview namespace and its pod. Confirm they are gone in the dashboard.

**In simple terms:** adding the `preview` label makes the preview get created; closing the PR makes the preview get deleted. The helper is used to select the latest labelled PR, wait for its deployment, and open it in Argo CD. ApplicationSet and Argo CD perform the automatic creation and cleanup.

**What to demonstrate:** Create and label a PR, run `bash preview.sh` once, and show that the helper selects the latest eligible PR and opens its preview Application in Argo CD. Then close that same PR in GitHub and show that ApplicationSet and Argo CD automatically remove the preview Application and its managed resources.

**Important source limitation:** The current ApplicationSet template uses `targetRevision: main` and `path: deploy/staging`. It creates a separate namespace for each eligible PR, but currently deploys the manifests from `main`, not the PR's feature branch.

**Important script side effect:** `preview.sh` is not a read-only dashboard launcher. It updates the replica count in the tracked staging Deployment manifest and can commit and push that change to `main`. Review your working tree before running it. The script is used for the one-command preview demonstration; closing the PR—not the script—triggers automatic cleanup.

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
