# POC 2 – GitOps and Automatic PR Previews

## 1. Repository structure

```text
deploy/staging/
  deployment.yaml
  service.yaml
argocd/
  staging-application.yaml
  pr-previews.yaml
```

The Deployment uses the verified signed image from POC 1. GitHub Actions updates its image digest after Cosign verification.

## 2. Argo CD staging auto-sync

Prerequisites: POC 1 cluster and Kyverno policy, Docker, kubectl, Git and GitHub CLI. Run from the repository root in Bash/WSL.

```bash
# Create the cluster only if it does not already exist
kind create cluster --name signing-demo --image kindest/node:v1.35.0 --wait 2m
kubectl config use-context kind-signing-demo
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.4/manifests/install.yaml
kubectl get pods -n argocd
# Apply after Argo CD is ready
kubectl apply -f argocd/staging-application.yaml
kubectl get applications -n argocd
kubectl get pods -n staging
```

The staging Application tracks `main` with automatic sync, pruning and self-healing enabled. As a quick test, commit a replica change from 1 to 2 to `main` and monitor `kubectl get pods -n staging -w`. Argo CD normally detects Git changes within its polling interval.

## 3. Automatic PR preview environments

Create a GitHub PAT with repository read access (Pull requests: read for a fine-grained token). Store it securely in the cluster:

```bash
read -rsp 'GitHub PR token: ' GITHUB_PR_TOKEN; echo
kubectl create secret generic github-pr-token -n argocd \
  --from-literal=token="$GITHUB_PR_TOKEN" --dry-run=client -o yaml | kubectl apply -f -
unset GITHUB_PR_TOKEN
kubectl apply -f argocd/pr-previews.yaml
gh auth login
```

The ApplicationSet uses the GitHub pullRequest generator, the `preview` label, a 60-second polling interval and `CreateNamespace=true`. Each eligible PR gets its own `pr-<number>` namespace. Applications track `main`, not unmerged PR code.

### Verify the Argo CD token assignment

Check the ApplicationSet token reference, confirm the Secret contains a non-empty `token` key without exposing its value, and inspect reconciliation logs:

```bash
kubectl get applicationset demo-app-pr-previews -n argocd \
  -o jsonpath='{.spec.generators[0].pullRequest.github.tokenRef}'; echo
kubectl get secret github-pr-token -n argocd \
  -o go-template='{{if index .data "token"}}Token key present{{else}}Token key missing or empty{{end}}{{"\n"}}'
kubectl logs -n argocd deployment/argocd-applicationset-controller --since=5m
```

Expected token reference: `github-pr-token`, key `token`. A present key does not prove the PAT is valid. Check controller logs for authentication errors and GitHub token settings for expiration; rotate the Secret using the setup command above if needed. Never print or commit the token.

## 4. Single-command PR-based replica automation

The locally configured `preview.sh` detects open preview PRs, selects the highest PR number by default, writes the PR count to `deploy/staging/deployment.yaml`, commits and pushes tracked changes to `main`, waits for the signed deployment and ready Pods, and opens the dashboard. GitHub Actions preserves the assigned replica count.

```bash
# From main, with the local preview.sh already configured
git switch main
bash preview.sh       # Auto-select the latest open preview PR
bash preview.sh 76    # Override the selection with PR-76
```

The optional PR argument overrides only the selected namespace/dashboard. The script validates that the supplied PR is open and labeled `preview`; an invalid selection exits with an error. Replica assignment still uses the total open preview PR count. With PRs #75–#78 open, the default selects `pr-78`, while `bash preview.sh 76` selects `pr-76`; both request four replicas per environment.

Example: four open PRs (#75–#78), all labeled `preview`, produce `replicas: 4` and select namespace `pr-78`. The optional automatic-labeling block in the local script labels otherwise unlabeled open PRs.

```bash
gh pr list --state open --label preview
kubectl get applications -n argocd
kubectl get all -n pr-78
```

Closing a PR removes it from the preview count. Run `bash preview.sh` again to update replicas. The shared manifest applies the count to staging and every preview namespace; four PRs do not mean four Pods cluster-wide.

**Setup note:** `preview.sh` is currently maintained locally and is not included in the repository. Keep a copy of the configured script to run Step 4 on another machine. The script changes tracked files and pushes to `main`; sufficient GitHub permissions and cluster capacity are required.
