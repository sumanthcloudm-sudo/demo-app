# POC 2 — Argo CD GitOps and PR Preview Environments

**Repository:** https://github.com/sumanthcloudm-sudo/demo-app

This README is the short setup, verification, and demo guide. The full implementation explanations and platform-specific installation instructions are preserved in [POC2-DETAILS.md](POC2-DETAILS.md).

## Deliverable 1 — Repository files

| Path | Purpose |
|---|---|
| [deploy/staging/](deploy/staging/) | Staging Deployment and Service manifests watched by Argo CD. |
| [argocd/staging-application.yaml](argocd/staging-application.yaml) | Argo CD Application for automatic deployment to `staging`. |
| [argocd/pr-previews.yaml](argocd/pr-previews.yaml) | ApplicationSet that discovers open PRs carrying the `preview` label. |
| [preview.sh](preview.sh) | Optional Bash helper; review its Git commit/push side effects in the detailed guide before running. |

## Deliverable 2 — Setup and verification

Run commands from the repository root. The commands below assume Git, Docker, kind, kubectl, and (for PR workflow) GitHub CLI are installed. Platform-specific installation steps are in [POC2-DETAILS.md](POC2-DETAILS.md).

### 1. Verify tools and select the existing cluster

```bash
git --version
docker --version
docker info
kind version
kubectl version --client
gh --version

kind get clusters
kubectl config get-contexts
kubectl config use-context kind-signing-demo
kubectl config current-context
kubectl get nodes -o wide
kubectl cluster-info
```

The existing kind cluster is `signing-demo` and its kubectl context is `kind-signing-demo`. Do not create another cluster. On Linux, use `sudo docker info` if your user cannot access Docker.

### 2. Install Argo CD only if it is not already installed

```bash
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side --force-conflicts -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl wait --for=condition=Available deployment --all -n argocd --timeout=5m
```

Skip these installation commands if Argo CD is already installed. The stable manifest URL changes over time; use a reviewed, pinned release for repeatable production installations.

### 3. Apply and verify the staging Application

```bash
kubectl apply -f argocd/staging-application.yaml
kubectl get application demo-app-staging -n argocd
kubectl get deployment demo-app -n staging -o wide
kubectl get service demo-app -n staging
kubectl get pods -n staging -o wide
```

The Application watches branch `main`, path `deploy/staging`, and automatically syncs to namespace `staging`. To demonstrate auto-sync, commit and push a small, safe change to a tracked staging manifest on `main`, then watch the Application in Argo CD and check the live resources again. Do not use a direct `kubectl apply` for the staging change; Git should be the source of truth.

### 4. Configure and verify PR preview discovery

The ApplicationSet requires the GitHub PR access Secret in namespace `argocd`, named `github-pr-token`, with key `token`. Configure a suitable read-only GitHub token using an approved secure method; do not commit or print the token.

```bash
kubectl get secret github-pr-token -n argocd
kubectl get secret github-pr-token -n argocd -o go-template='{{if .data.token}}key token: present{{else}}key token: missing{{end}}'
kubectl apply -f argocd/pr-previews.yaml
kubectl get applicationsets.argoproj.io demo-app-pr-previews -n argocd
```

Create a feature branch with a real change, open a PR targeting `main`, and add the exact `preview` label. Replace `123` below with the actual PR number. The generator polls approximately every 60 seconds; allow time for discovery and Argo CD reconciliation.

```bash
PR_NUMBER=123
APP_NAME="demo-app-pr-$PR_NUMBER"
PREVIEW_NAMESPACE="pr-$PR_NUMBER"

kubectl get application "$APP_NAME" -n argocd
kubectl get namespace "$PREVIEW_NAMESPACE"
kubectl get deployment demo-app -n "$PREVIEW_NAMESPACE" -o wide
kubectl get pods -n "$PREVIEW_NAMESPACE" -o wide
kubectl rollout status deployment/demo-app -n "$PREVIEW_NAMESPACE" --timeout=300s
```

A generated Application and namespace should appear for the open, labeled PR. The current ApplicationSet source uses `main` and `deploy/staging`; it creates a separate namespace but does not deploy the PR head branch.

### 5. Verify automatic cleanup

Close the same PR in GitHub. Do not manually delete its Application or namespace; manual deletion would not demonstrate automatic cleanup. After the next ApplicationSet poll and Argo CD finalizer/reconciliation work, run:

```bash
kubectl get application "$APP_NAME" -n argocd
kubectl get namespace "$PREVIEW_NAMESPACE"
kubectl get pods -n "$PREVIEW_NAMESPACE"
```

When cleanup is complete, the generated Application and namespace should return `NotFound`. A namespace in `Terminating` is not yet fully deleted. Allow time for cleanup; if resources remain, inspect ApplicationSet controller deletion policy, Application finalizers, and namespace events.

## Deliverable 3 — 10-minute screen-share demo

| Time | Demonstration |
|---|---|
| 0–1 min | Show repository structure, `deploy/staging/`, the staging Application, and the PR ApplicationSet. |
| 1–5 min | Commit and push a safe staging manifest change to `main`; show Argo CD auto-sync and verify Deployment/Pods in `staging`. |
| 5–8 min | Open a PR targeting `main`, add the `preview` label, wait for discovery, and show its generated Application, `pr-<number>` namespace, and Pods. |
| 8–9 min | Close the same PR; show the generated Application and namespace disappearing after reconciliation. Do not manually delete them. |
| 9–10 min | Summarize the observed results and explain that preview namespaces currently source manifests from `main`, not the PR head branch. |

Show actual live status during the demo. Expected names and outcomes in this README are checks to perform, not claims that a test has already passed.
