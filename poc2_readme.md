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
| [`preview.sh`](preview.sh) | Helper that selects the latest open PR labelled `preview` by default, or uses a supplied PR number as an override; it updates the staging replica count, waits for that preview, and opens it in Argo CD. |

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

### D. Create and assign a read-only GitHub Personal Access Token

The PR ApplicationSet must read open Pull Requests and their `preview` labels. It reads the credential from a Kubernetes Secret in the `argocd` namespace. The repository stores only the Secret reference—not the token itself.

**1. Create a fine-grained GitHub token**

1. Open GitHub Fine-grained personal access tokens and select **Generate new token**.
2. Name it `argocd-pr-discovery` (or another clear name).
3. Set **Resource owner** to `sumanthcloudm-sudo`.
4. Under **Repository access**, select **Only select repositories**, then choose `demo-app`.
5. Under **Repository permissions**, set:
   - **Metadata: Read-only**.
   - **Pull requests: Read-only**.
6. Do not grant write permissions. Set an expiry, generate the token, and copy it securely. GitHub will not display the token again.

**2. Store the token as a Kubernetes Secret**

Run in Git Bash. The prompt hides the token while you paste it. This command creates the Secret if it does not exist, or updates it if it already exists:

```bash
read -rsp "Paste GitHub token: " GITHUB_TOKEN
echo
kubectl create secret generic github-pr-token \
  --namespace argocd \
  --from-literal=token="$GITHUB_TOKEN" \
  --dry-run=client -o yaml | kubectl apply -f -
unset GITHUB_TOKEN
```

The `argocd` namespace must exist before this command. The Secret name and key must exactly match the ApplicationSet reference: `github-pr-token` and `token`.

**3. Track whether the GitHub token is configured in Argo CD**

The token is not an Argo CD login token. It is a GitHub Personal Access Token stored as a Kubernetes Secret and referenced by the PR ApplicationSet so it can check repository Pull Requests.

Run these checks whenever you want to confirm whether the token is assigned:

```bash
# Confirm which Secret and key the ApplicationSet references
kubectl get applicationset demo-app-pr-previews -n argocd \
  -o jsonpath='Secret: {.spec.generators[0].pullRequest.github.tokenRef.secretName}{"\\n"}Key: {.spec.generators[0].pullRequest.github.tokenRef.key}{"\\n"}'

# Check whether the Secret exists
kubectl get secret github-pr-token -n argocd

# Check whether the token data key is present, without displaying its value
kubectl get secret github-pr-token -n argocd \
  -o jsonpath='{.data.token}' | grep -q . \
  && echo "GitHub token is assigned" \
  || echo "GitHub token is missing"
```

Expected reference: Secret `github-pr-token`, key `token`. If the final command reports that the token is missing, create or update the Secret using Step 2 above. These checks confirm that the Secret is configured; they do not prove that the token is still valid or has the required GitHub permissions. Do not use `kubectl get secret ... -o yaml` in screenshots or logs because it displays encoded credential data.

The token is used by the ApplicationSet only for GitHub PR discovery. It is separate from the Git credentials used by `preview.sh` to push changes to `main`. Never commit the token or paste it into repository files, README text, screenshots, or chat.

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
- The ApplicationSet references the `github-pr-token` Secret in namespace `argocd`, using the `token` key. Check the Secret reference and confirm that the key is present using the commands in **Section 4.D.3 — Track whether the GitHub token is configured in Argo CD**. These checks confirm configuration, not token validity or permissions.
- GitHub CLI (`gh`) is installed and authenticated; Git is authenticated with permission to push to `main`.
- Run the helper from the repository root in a compatible Bash terminal. On Windows, use Git Bash with `powershell.exe` available.
- Switch to `main` and review `git status --short` before running the helper. The script pulls from `origin/main`, edits the staging replica count, and may commit and push that change to `main`.

### Test 1 — Create a preview environment

**Step 1: Open a labelled Pull Request**

1. Create a feature branch, make a small change, commit it, and push the branch to GitHub.
2. Open a Pull Request with `main` as the base branch.
3. Add the exact `preview` label to the open PR.

**Step 2: Run the helper**

From the repository root, switch to `main` and run the helper:

```bash
git switch main
bash preview.sh
```

By default, the helper asks GitHub for all open PRs carrying the exact `preview` label and selects the highest-numbered matching PR. This is the automatic default; you do not need to supply a PR number.

**Optional: override the automatic selection**

If you want to target a particular open PR instead, pass its number as the first argument:

```bash
bash preview.sh 123
```

The supplied PR number overrides the automatic selection. It must still identify an open PR in this repository with the exact `preview` label; otherwise, the script exits with an error. Leave out the number to let the helper select the highest-numbered eligible PR automatically.

**Example: what you will see**

If PR #123 is the latest open PR with the `preview` label, `bash preview.sh` selects it automatically. If you run `bash preview.sh 123`, the helper explicitly selects PR #123 instead. The PR number is then used in the generated preview names:

| Where to look | Automatically generated name |
|---|---|
| GitHub Pull Request | `#123` |
| Argo CD Application | `demo-app-pr-123` |
| Kubernetes namespace | `pr-123` |

You do not need to type a PR number when using automatic selection. You also do not create the namespace or apply Kubernetes files yourself.

**Step 3: What happens after you run the command**

The helper:
1. Pulls the latest `main` branch.
2. Finds the open PRs carrying the `preview` label and selects the highest PR number.
3. Counts all open PRs carrying that label and sets the staging Deployment's replica count to that number.
4. Commits and pushes the staging manifest change to `main` if the file changed.
5. Waits for the selected PR's Application and namespace to appear and for its Deployment to become ready.
6. Opens the Argo CD dashboard directly on that PR's preview Application.

Separately, the ApplicationSet checks GitHub every 60 seconds. It creates an Argo CD Application and a matching namespace for every open PR with the `preview` label. Argo CD then deploys the configured manifests.

**Step 4: Check the result in Argo CD**

The helper opens the selected preview Application in the Argo CD dashboard. Confirm that it becomes `Synced` and `Healthy`, and that the Deployment and pod are ready.

### Test 2 — Automatically clean up the preview

1. Go back to the same PR in GitHub and click **Close pull request**. Do not merge it.
2. Do not run a delete command. Do not manually delete the Application, namespace, Deployment, or pod.
3. Wait for the ApplicationSet's next GitHub check (up to approximately 60 seconds), then allow Argo CD to process the removal.
4. Refresh the Argo CD dashboard. The preview Application for that closed PR should disappear.
5. Argo CD automatically removes the resources managed by that preview Application, including the preview namespace and its pod. Confirm they are gone in the dashboard.

**In simple terms:** adding the `preview` label makes the preview get created; closing the PR makes the preview get deleted. The helper is used to select the latest labelled PR, wait for its deployment, and open it in Argo CD. ApplicationSet and Argo CD perform the automatic creation and cleanup.

**What to demonstrate:** Create and label a PR, run `bash preview.sh` once, and show that the helper selects the highest-numbered eligible PR and opens its preview Application in Argo CD. Optionally demonstrate the override with `bash preview.sh 123` using an eligible PR. Then close the selected PR in GitHub and show that ApplicationSet and Argo CD automatically remove the preview Application and its managed resources.

**Important source limitation:** The current ApplicationSet template uses `targetRevision: main` and `path: deploy/staging`. It creates a separate namespace for each eligible PR, but currently deploys the manifests from `main`, not the PR's feature branch.

**Important script side effect:** `preview.sh` is not a read-only dashboard launcher. It updates the replica count in the tracked staging Deployment manifest and can commit and push that change to `main`. Review your working tree before running it. The script is used for the one-command preview demonstration; closing the PR—not the script—triggers automatic cleanup.


## 7. Open-source alternatives and quick integration (white-paper reference)

The following tools are possible open-source alternatives for the components used in this POC. They are alternatives, not all direct drop-in replacements; changing a component may require adapting manifests, authentication, APIs, or automation.

| Component used in this POC | Open-source alternative | Quick integration approach |
|---|---|---|
| Docker Engine / container runtime | Podman | Build the same container image with `podman build`; use a compatible image registry and update CI commands if needed. |
| kind local Kubernetes cluster | k3d or Minikube | Create a local cluster, switch the kubectl context, and apply the existing Kubernetes manifests. |
| Kubernetes | k3s or MicroK8s | Install the distribution, configure kubectl access, and deploy the same Kubernetes resources; check ingress, storage, and networking differences. |
| GitHub repository and Pull Requests | Forgejo or Gitea | Mirror/import the repository, configure Git access, and adapt PR discovery in the ApplicationSet or helper to the provider's API. |
| GitHub CLI (`gh`) | Forgejo CLI/API scripts or GitLab CLI for GitLab | Replace `gh` PR queries with the chosen provider's CLI/API and preserve the open-PR and exact-label filtering logic. |
| GitHub Actions | Jenkins or Tekton | Recreate the build, test, image-push, signing, and manifest-update stages in a pipeline. |
| Argo CD | Flux CD | Configure a Git source and Flux Kustomization for staging. For PR previews, add a separate automation/controller to discover PRs and create per-PR resources; Flux does not replace this ApplicationSet PR-generator workflow one-for-one. |
| Argo CD ApplicationSet | A CI/API automation controller or custom Kubernetes controller | Watch eligible PR events or poll the provider API, then create and remove per-PR deployment resources and namespaces. |
| Helm | Kustomize | Store environment-specific overlays and configure the GitOps controller to apply the appropriate overlay. |
| Sigstore Cosign | Notation (Notary Project) | Sign and verify OCI artifacts with Notation, then configure the admission policy and trust material for Notation signatures. |
| Kyverno image-signature policy | OPA Gatekeeper with Ratify | Install Gatekeeper and Ratify, configure the required trust policy, and enforce signature verification at admission. Gatekeeper alone is not a direct replacement for Kyverno's image-verification feature. |

**Integration principle:** Preserve the security and delivery flow when substituting tools: source control and PR discovery → CI build and image publication → image signing → GitOps deployment → Kubernetes admission verification. Validate the alternative's authentication model, signature format, policy support, and cleanup behaviour before using it in a production design.
