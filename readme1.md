# POC 2: GitOps and Automatic PR Preview Environments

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
int i=0;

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

### Task 1.2 – Review the implementation files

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

```bash
kubectl get pods -n argocd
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

## Step 4 – Run the preview automation script

**Implementation:** [preview.sh](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/preview.sh).

### Task 4.1 – Prepare the local environment

```bash
git switch main
git status --short
kubectl config use-context kind-signing-demo
```

Ensure GitHub CLI is authenticated, there are no unrelated staged or tracked changes, and at least one open PR has the `preview` label. The script commits tracked changes and pushes to main, so repository write permission and sufficient cluster capacity are required.

### Task 4.2 – Automatically select the latest PR

```bash
bash preview.sh
```

The script fetches all open PRs labeled `preview`, sorts PR numbers in descending order and selects the highest PR number automatically. No PR number needs to be entered.

Once the selected preview environment is ready, the script automatically opens its Application in the Argo CD dashboard. In the dashboard, verify that the preview Application (`demo-app-pr-<number>`) has been created in the corresponding `pr-<number>` namespace, the Sync Status is **Synced**, the Health Status is **Healthy**, and the expected number of replicas is running. Keep the terminal open while viewing the dashboard; press Ctrl+C to stop port forwarding when finished.

### Example behavior

Assume four open PRs numbered 75, 76, 77 and 78, all labeled `preview`.

| Command | Selected PR | Selected namespace | Configured replicas per environment |
|---|---:|---|---:|
| `bash preview.sh` | 78 | `pr-78` | 4 |
| `bash preview.sh 76` | 76 | `pr-76` | 4 |
| `bash preview.sh 99` (not eligible) | Rejected | None | No update |

### Task 4.3 – Understand what the script does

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

### Task 4.4 – Day 5 Demo Validation

**Test 1 – Automatic Preview Creation**

- Open a new test pull request in [GitHub](https://github.com/sumanthcloudm-sudo/demo-app/pulls) and assign the `preview` label.
- Allow the ApplicationSet to detect the PR during its 60-second polling cycle, without running `preview.sh`.
- Verify that Argo CD creates the corresponding Application (`demo-app-pr-<number>`), namespace (`pr-<number>`) and application Pods.
- Confirm that the Application is Synced and Healthy in the Argo CD dashboard.

**Test 2 – Automatic Preview Cleanup**

- Close the same test pull request in GitHub.
- Allow the ApplicationSet to reconcile and clean up the preview resources.
- Confirm that the corresponding Application, namespace and Pods are automatically deleted. Namespace deletion may take additional time after PR discovery.

Both tests must work without manually deploying or deleting Kubernetes application resources. The `preview.sh` script is an additional automation feature and is not required for ApplicationSet preview creation or cleanup. Record the actual demo results after testing on the local cluster.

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
