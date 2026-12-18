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

**1. Create and label a Pull Request in GitHub**

Create a feature branch, make a change, commit and push it. Open a Pull Request with `main` as the base branch, then add the exact `preview` label.

**2. Run the one-command helper**

From the repository root, switch to `main` and run:

```bash
git switch main
bash preview.sh
```

You do not need to enter a PR number. The script uses GitHub CLI to find open PRs with the exact `preview` label and automatically selects the highest-numbered eligible PR.

**Example**

Suppose you pushed a change from feature branch `feature/login-update` and opened PR #123 against `main), then added the `preview` label. When you run the command above, the script finds PR #123 automatically (if it is the highest-numbered open PR carrying that label). It then uses that PR number to wait for the generated preview and opens the matching Argo CD Application in your browser:

- GitHub Pull Request: `#123`
- Argo CD Application: `demo-app-pr-123`
- Kubernetes namespace: `pr-123`

You do not type `123), create the namespace, or apply Kubernetes manifests manually. The number is discovered automatically from GitHub and appears in the generated Argo CD Application.

**3. What the script does automatically**

- Pulls the latest `main` branch.
- Finds open Pull Requests carrying the `preview` label and selects the latest one.
- Counts the open preview PRs and updates the replica count in `deploy/staging/deployment.yaml` to that number.
- Commits and pushes the tracked change to `main` when a change is present.
- Waits for the selected PR's Argo CD Application and namespace to appear, then waits for the Deployment to use the latest source commit and become ready.
- Displays the resources and opens the Argo CD dashboard directly on the selected preview Application.

**4. Confirm the preview in Argo CD**

The ApplicationSet polls GitHub every 60 seconds. It generates the Application and namespace using the PR number automatically. In the dashboard, confirm the generated Application is `Synced` and `Healthy`, and that its Deployment and pod are ready.

The PR number is discovered by the script and ApplicationSet; do not type it into a command or create the namespace manually.

### Test 2 — Automatic cleanup after closing the Pull Request

1. Return to the same Pull Request in GitHub and select **Close pull request**. You do not need to merge it.
2. Do not run `kubectl delete` and do not manually delete the Application, namespace or pod.
3. Wait for the next ApplicationSet poll (approximately 60 seconds), then allow Argo CD to process the deletion.
4. Refresh the Argo CD dashboard. The generated preview Application should disappear. Argo CD's Application finalizer cleans up the resources managed by that Application, including the preview namespace and its pod.
5. Confirm in the dashboard that the preview Application and its resources have been removed. No PR number or manual cleanup command is required.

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
