# AccIDion – POC 2: GitOps and Automatic PR Preview Environments

## Objective

Extend POC 1 using the existing local `kind` cluster. Argo CD pulls deployment manifests from GitHub and automatically synchronizes staging and PR preview environments. GitHub Actions builds, signs and verifies the image, then updates the image digest in Git. GitHub Actions does not run `kubectl apply` or deploy directly to Kubernetes.

**Scope:** Local laptop, sample app from POC 1, Argo CD, staging auto-sync and temporary preview namespaces. AWS, EKS, paid cloud services, databases, custom DNS and real AccIDion microservices are out of scope.

## Prerequisites

- Complete [POC 1](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/README.md), including the Kyverno image-signature policy.
- Start Docker; install kind, kubectl, Git, GitHub CLI, Bash and curl.
- Use WSL on Windows for the existing automation script (it uses `powershell.exe` to open the dashboard and GNU sed).
- Have GitHub repository read access and permission to create/label PRs and push to main for the automation step.

Run the following tasks in order from the repository root. Skip one-time setup that is already completed.

## Step 1 – Prepare the repository and deployment files

### Task 1.1 – Clone or update the repository

For a new checkout:

```bash
git clone https://github.com/sumanthcloudm-sudo/demo-app.git
cd demo-app
```

For an existing checkout:

```bash
git switch main
git pull --rebase origin main
git status
```

### Task 1.2 – Authenticate GitHub CLI

```bash
gh auth status
```

If not authenticated, run:

```bash
gh auth login
```

This developer login is separate from the ApplicationSet PAT configured in Step 3.

### Task 1.3 – Review the implementation files

| File (click to open) | Purpose |
|---|---|
| [deploy/staging/deployment.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/deploy/staging/deployment.yaml) | Deploys the signed image by digest and defines replicas. |
| [deploy/staging/service.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/deploy/staging/service.yaml) | ClusterIP Service on port 8080. |
| [argocd/staging-application.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/argocd/staging-application.yaml) | Staging GitOps Application. |
| [argocd/pr-previews.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/argocd/pr-previews.yaml) | Pull Request Generator and preview Application template. |
| [preview.sh](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/preview.sh) | Latest-PR selection, optional PR override, replica automation and dashboard. |
| [.github/workflows/build-and-sign.yml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/.github/workflows/build-and-sign.yml) | Builds, signs, verifies and updates the deployment digest in Git. |
| [policies/verify-image.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/policies/verify-image.yaml) | POC 1 Kyverno signature policy. |

## Step 2 – Install Argo CD and configure staging auto-sync

### Task 2.1 – Select the POC 1 cluster

```bash
kind get clusters
kubectl config use-context kind-signing-demo
kubectl get nodes
kubectl get clusterpolicy verify-demo-app-signature
```

If the cluster or Kyverno policy is missing, complete the cluster and policy setup in [POC 1](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/README.md) before continuing.

### Task 2.2 – Install Argo CD (one-time setup)

Check whether it is already installed:

```bash
kubectl get pods -n argocd
```

If not installed, use the version specified in the POC 1 documentation:

```bash
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.4/manifests/install.yaml
```

Check readiness before proceeding:

```bash
kubectl get pods -n argocd
kubectl rollout status deployment/argocd-applicationset-controller -n argocd --timeout=300s
kubectl rollout status deployment/argocd-repo-server -n argocd --timeout=300s
```

### Task 2.3 – Register the staging Application

```bash
kubectl apply -f argocd/staging-application.yaml
```

This is a one-time administrator bootstrap command, not a deployment step in GitHub Actions.

```bash
kubectl get application demo-app-staging -n argocd
kubectl get all -n staging
```

Expected: the Application becomes Synced/Healthy and the sample application runs in `staging`. The Application tracks `main`, watches `deploy/staging` and enables auto-sync, pruning, self-healing and namespace creation.

### Task 2.4 – Validate automatic staging synchronization

In GitHub, edit [deployment.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/deploy/staging/deployment.yaml) through a test branch and PR. Change the replica count from 1 to 2 (or select a different count if the current value is already 2), then merge to main. Do not apply the Deployment manually.

Monitor the result from your laptop:

```bash
kubectl get deployment demo-app -n staging -w
```

Expected: the Deployment replica count follows Git automatically. Target: within three minutes for Git synchronization; image builds, admission checks and Pod readiness may take additional time. Press Ctrl+C to stop watching.

## Step 3 – Configure automatic PR preview environments

### Task 3.1 – Configure the GitHub Personal Access Token (PAT)

In GitHub, open Settings → Developer settings → Personal access tokens → Fine-grained tokens. Create a token limited to the demo-app repository with Pull requests: Read permission. Set an expiration date. Do not put the token in Git, README files or terminal logs.

| Credential tracking | Configuration |
|---|---|
| Type / purpose | GitHub PAT for read-only PR discovery |
| Consumer | Argo CD ApplicationSet controller |
| Kubernetes namespace | `argocd` |
| Secret name / key | `github-pr-token` / `token` |
| Repository | `sumanthcloudm-sudo/demo-app` |
| Token owner / expiration | Verify locally; record only non-secret metadata |
| Reference | [pr-previews.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/argocd/pr-previews.yaml) |

Check whether the Secret already exists:

```bash
kubectl get secret github-pr-token -n argocd
```

If missing, create it using the hidden input prompt (Bash/WSL). Do not run with shell tracing enabled:

```bash
read -rsp 'GitHub PR token: ' GITHUB_PR_TOKEN
echo
kubectl create secret generic github-pr-token -n argocd --from-literal=token="$GITHUB_PR_TOKEN"
unset GITHUB_PR_TOKEN
```

Verify the Secret without displaying its value:

```bash
kubectl get secret github-pr-token -n argocd
```

The ApplicationSet uses:

```yaml
tokenRef:
  secretName: github-pr-token
  key: token
```

The GitHub PAT is not an Argo CD login/API token. The staging Application has no explicit PAT reference. The actual live Secret, token owner, permissions, expiry and any separate Argo CD API tokens require local/administrator verification. For a shared environment, prefer a dedicated least-privilege credential and track its rotation or revocation.

### Task 3.2 – Register the ApplicationSet

```bash
kubectl apply -f argocd/pr-previews.yaml
kubectl get applicationset demo-app-pr-previews -n argocd
```

The configuration uses the GitHub Pull Request Generator, filters open PRs labeled `preview`, polls every 60 seconds and automatically creates a separate Application and namespace per eligible PR. Namespace tracking metadata and a resource deletion finalizer are configured for cleanup when eligibility ends.

### Task 3.3 – Create or label a test PR

Open a test pull request in [GitHub](https://github.com/sumanthcloudm-sudo/demo-app/pulls) and assign the `preview` label. If the label does not exist, create it once:

```bash
gh label create preview --description "Create a temporary preview environment" --color 0E8A16
```

List eligible PRs:

```bash
gh pr list --state open --label preview
```

After reconciliation, check:

```bash
kubectl get applications -n argocd
kubectl get namespaces
```

Expected: for an eligible PR numbered 78, Argo CD creates Application `demo-app-pr-78` and namespace `pr-78`. Each preview currently deploys the signed configuration from `main`, not the unmerged PR branch. Automatic namespace deletion is a POC requirement; runtime confirmation is still pending.

## Step 4 – Run the preview automation script

**Implementation:** [preview.sh](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/preview.sh).

### Task 4.1 – Prepare the local environment

```bash
git switch main
git pull --rebase origin main
git status --short
kubectl config current-context
gh auth status
gh pr list --state open --label preview
```

Confirm the context is `kind-signing-demo` and there are no unrelated staged or tracked changes. The script uses `git add -u` and commits tracked changes before pushing to main; it needs write permission and sufficient cluster capacity. It does not automatically label PRs.

The existing script opens the dashboard using HTTP via loopback port forwarding and Windows PowerShell. Check whether the local Argo CD server has the matching HTTP setting:

```bash
kubectl get configmap argocd-cmd-params-cm -n argocd -o jsonpath='{.data.server\.insecure}'
echo
```

If this is not `true`, the default TLS-enabled server may not work with the script's HTTP dashboard check. Use the manual HTTPS dashboard access below or have the local POC administrator review the dashboard configuration. Do not disable TLS on shared or production environments just to run this POC.

### Task 4.2 – Automatically select the latest PR (default)

```bash
bash preview.sh
```

The script fetches all open PRs labeled `preview`, sorts PR numbers in descending order and selects the highest PR number automatically. No PR number needs to be entered.

### Task 4.3 – Override the latest PR with a specific number (optional)

```bash
bash preview.sh 76
```

Replace 76 with any currently open PR number carrying the `preview` label. The supplied number overrides the default selection. Invalid, closed or unlabeled PRs are rejected; if no eligible PRs exist, the script exits.

**Choose either Task 4.2 or Task 4.3 for a run.** The override changes the selected preview namespace, not the replica count or the ApplicationSet's other preview environments.

### Example behavior

Assume four open PRs numbered 75, 76, 77 and 78, all labeled `preview`.

| Command | Selected PR | Selected namespace | Configured replicas per environment |
|---|---:|---|---:|
| `bash preview.sh` | 78 | `pr-78` | 4 |
| `bash preview.sh 76` | 76 | `pr-76` | 4 |
| `bash preview.sh 99` (not eligible) | Rejected | None | No update |

### Task 4.4 – Understand what the script does

1. Pulls the latest main branch.
2. Discovers all open preview-labeled PRs and counts them.
3. Selects the highest PR number by default or uses the provided number.
4. Updates the replica count in `deploy/staging/deployment.yaml` to the eligible PR count.
5. Commits tracked changes and pushes to main.
6. Waits for the selected preview Application and namespace.
7. Waits for the expected source commit and replica count after GitHub Actions signs/verifies the image and Argo CD syncs it.
8. Checks the Deployment rollout and displays Kubernetes resources.
9. Opens the selected Argo CD Application dashboard using a dynamically assigned local port.

**Important:** Staging and every preview use the same deployment manifest, so four eligible PRs mean four replicas in each of the five environments (20 desired application replicas in total). Replica updates require running the script; ApplicationSet independently manages preview Applications. If no PRs are eligible, the script exits without scaling the deployment to zero.

### Task 4.5 – Verify the selected preview

In another terminal, use the PR number printed by the script (78 below is an example):

```bash
PR_NUMBER=78
kubectl get application "demo-app-pr-$PR_NUMBER" -n argocd
kubectl get deployment demo-app -n "pr-$PR_NUMBER"
kubectl get pods -n "pr-$PR_NUMBER"
kubectl get service demo-app -n "pr-$PR_NUMBER"
```

Expected: the Application is Synced/Healthy, the Deployment has the configured replicas and the Pods are ready. Check [GitHub Actions](https://github.com/sumanthcloudm-sudo/demo-app/actions/workflows/build-and-sign.yml) if the image update is delayed.

For manual dashboard access, if needed, open a separate terminal:

```bash
kubectl port-forward -n argocd --address 127.0.0.1 svc/argocd-server 8080:443
```

Open `https://localhost:8080` for the default TLS-enabled Argo CD server (or `http://localhost:8080` if the local server is already configured for HTTP). Use the authorized Argo CD account. Stop port forwarding with Ctrl+C. The script also keeps its own port forwarding alive until interrupted.

## Implementation status and demo checklist

| Task | Status |
|---|---|
| Deployment and Service YAML | Available in GitHub |
| Argo CD staging Application | Configured in GitHub |
| ApplicationSet PR preview configuration | Configured in GitHub |
| PAT Secret reference | Verified in YAML; actual credential requires local verification |
| Automatic latest PR selection | Implemented in preview.sh |
| Manual PR number override | Implemented in preview.sh |
| Replica count automation and dashboard | Implemented in preview.sh |
| Staging auto-sync within three minutes | Local validation required |
| Automatic namespace deletion after PR closure | Local validation required |
| End-to-end demo | Pending final local validation |

All application deployments follow the pull-based GitOps flow: Developer → GitHub → GitHub Actions (build/sign/verify and update Git) → Argo CD (pull and reconcile) → local Kubernetes with Kyverno admission verification.

The repository configuration and script behavior were reviewed; live cluster execution, token validity and demo results have not been independently verified.
