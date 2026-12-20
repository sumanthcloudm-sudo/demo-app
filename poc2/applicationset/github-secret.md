# GitHub token Secret for the PR generator

The ApplicationSet controller calls the GitHub API to discover pull requests and their labels. Create a fine-grained GitHub Personal Access Token with access limited to this repository.

## Required token permissions

For this public/private repository use a fine-grained token scoped to `sumanthcloudm-sudo/demo-app` with:
- **Metadata:** Read-only
- **Pull requests:** Read-only

If GitHub's token UI requires an expiration, choose an appropriate short expiration and rotate the token before it expires. Do not grant Contents write, Actions write, Administration, or other permissions for this PR-discovery task.

## Create the Kubernetes Secret locally

First ensure the namespace exists and your current context is the POC 1 cluster:

```bash
kubectl config use-context kind-signing-demo
kubectl get namespace argocd
```

Read the token without echoing it, then create/update the Secret:

```bash
read -s -p "GitHub read-only PAT: " GITHUB_TOKEN
echo
kubectl create secret generic github-token \
  --namespace argocd \
  --from-literal=token="$GITHUB_TOKEN" \
  --dry-run=client -o yaml | kubectl apply -f -
unset GITHUB_TOKEN
```

Verify only the Secret metadata (do not print its data):

```bash
kubectl get secret github-token -n argocd
```

The ApplicationSet references Secret `github-token`, key `token`. The Secret must be in the same `argocd` namespace as the ApplicationSet controller.

**Security:** Never paste the PAT into a YAML file, README, GitHub issue, screenshot, or commit. If it is accidentally exposed, revoke it in GitHub and create a replacement.
