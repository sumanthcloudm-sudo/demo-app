# POC 2 — GitOps with Argo CD and PR Preview Environments

**Repository:** https://github.com/sumanthcloudm-sudo/demo-app

## 1. What is this POC?

In AccIDion, developers and GitHub Actions do not push application changes straight to the cluster with `kubectl apply`. Instead, the cluster pulls the desired configuration from Git. This is called **GitOps**.

POC 2 builds on the local `kind` cluster from POC 1 and demonstrates two workflows:

1. **Staging GitOps:** YAML changes merged to `main` in `deploy/staging/` are detected by Argo CD and synchronized to the `staging` namespace.
2. **PR preview environments:** An open Pull Request (PR) with the `preview` label gets its own `pr-<number>` namespace and sample app. When the PR is closed or no longer matches the label filter, the generated Argo CD Application and its managed resources are removed.

Everything runs on your laptop. No AWS, EKS, paid cloud, real databases, custom DNS, or TLS setup is required. The app uses the signed, digest-pinned `demo-app` image from POC 1.

## 2. Terminology

- **GitOps:** Git is the source of truth. The cluster pulls and matches what Git says.
- **Pull model:** The cluster fetches changes itself. The opposite is push, where a pipeline runs `kubectl apply`.
- **kind:** Kubernetes in Docker; a local cluster for testing.
- **kubectl:** Command-line tool for communicating with Kubernetes.
- **Namespace:** A separate area inside a cluster. This POC uses `argocd`, `staging`, and `pr-<number>`.
- **Deployment:** Kubernetes configuration that specifies the container image and replica count.
- **Service:** Gives pods a stable network address.
- **Argo CD:** GitOps tool that watches Git and synchronizes the cluster.
- **Application (Argo CD):** Maps one watched Git path to a destination cluster namespace.
- **ApplicationSet:** A template that creates multiple Argo CD Applications automatically.
- **Pull Request generator:** ApplicationSet generator that creates an Application for each matching open PR.
- **Automated sync:** Argo CD applies Git changes automatically.
- **`prune: true`:** Argo CD deletes managed resources that are removed from the desired Git state.
- **`selfHeal: true`:** Argo CD corrects manual changes made directly to managed cluster resources.
- **`requeueAfterSeconds`:** How often the PR generator checks GitHub. This POC uses 60 seconds.
- **Personal Access Token (PAT):** GitHub token with read-only access so the generator can read PRs and labels.
- **Secret:** Kubernetes object used to store the token in the cluster.
- **Finalizer:** Allows Argo CD to delete resources managed by an Application when that Application is deleted.
- **`CreateNamespace=true`:** Argo CD creates the destination namespace if it does not exist.

## 3. Install software and check versions

Install or verify the tools below one by one, in this order. POC 2 reuses the kind cluster from POC 1, so do not create another cluster. If a tool is already installed, run its check command and move to the next tool.

Run Linux commands in Ubuntu or the Ubuntu terminal in WSL2. On Windows, Docker Desktop with WSL2 integration enabled is also supported.

### 1. Git

Git is used to clone and manage the repository.

- **Ubuntu / Windows WSL2:**
  ```bash
  sudo apt-get update
  sudo apt-get install -y git
  git --version
  ```
- **macOS:**
  ```bash
  brew install git
  git --version
  ```

**Check:** `git --version`. Confirm that Git prints its installed version.

### 2. Docker

Docker runs the containers used by the existing local kind cluster.

- **Ubuntu / Windows WSL2 using Docker Engine:**
  ```bash
  curl -fsSL https://get.docker.com | sudo sh
  sudo usermod -aG docker $USER
  ```
  Log out and back in, or restart the WSL2 session, so the group change takes effect. Then start Docker:
  ```bash
  sudo systemctl enable --now docker
  ```
- **Windows using Docker Desktop:** Install Docker Desktop for Windows, start it, and enable WSL2 integration for your Ubuntu distribution in Docker Desktop settings.
- **macOS:** Install Docker Desktop:
  ```bash
  brew install --cask docker
  ```
  Open Docker from Applications and wait until it has started.

**Check:** Run both commands:
```bash
docker --version
docker info
```
The first prints the Docker version. The second confirms that the Docker engine is running. If it cannot connect to the daemon, start Docker before continuing.

### 3. kind

kind creates and manages the local Kubernetes cluster. POC 2 uses the cluster created for POC 1.

- **Ubuntu / Windows WSL2:**
  ```bash
  curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.27.0/kind-linux-amd64
  sudo install -o root -g root -m 0755 kind /usr/local/bin/kind
  ```
- **macOS:**
  ```bash
  brew install kind
  ```

**Check:**
```bash
kind version
kind get clusters
```
Confirm that kind prints its version and that the existing POC 1 cluster, `signing-demo`, is listed.

### 4. kubectl

kubectl communicates with the Kubernetes cluster.

- **Ubuntu / Windows WSL2:**
  ```bash
  curl -LO https://dl.k8s.io/release/v1.34.0/bin/linux/amd64/kubectl
  sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl
  ```
- **macOS:**
  ```bash
  brew install kubectl
  ```

**Check:**
```bash
kubectl version --client
kubectl config current-context
kubectl get nodes
```
The current context must be `kind-signing-demo`, and the node should be Ready. If needed, select the POC 1 context:
```bash
kubectl config use-context kind-signing-demo
```

### 5. GitHub CLI

GitHub CLI is used by `preview.sh` to find open pull requests with the `preview` label.

- **Ubuntu / Windows WSL2:**
  ```bash
  sudo apt update
  sudo apt install -y gh
  ```
- **macOS:**
  ```bash
  brew install gh
  ```

**Check and sign in:**
```bash
gh --version
gh auth login
gh auth status
```
Complete the sign-in prompts. `gh auth status` should confirm that you are logged in. The GitHub CLI login is needed for the local `preview.sh` helper; it is separate from the read-only GitHub token that the Argo CD ApplicationSet uses to discover pull requests.

### Argo CD

Do not install Argo CD as a separate laptop application. It is installed inside the existing Kubernetes cluster in Step 2. After installation, check it with:
```bash
kubectl get pods -n argocd
```

## 4. Files and folders, in the order you use them

All paths below are inside the repository:

https://github.com/sumanthcloudm-sudo/demo-app

Start with `deploy/staging/deployment.yaml`, then use the remaining files in this order:

| File | Purpose |
|---|---|
| `deploy/staging/deployment.yaml` | Deployment for the POC 1 signed `demo-app` image; desired replica count is controlled here. |
| `deploy/staging/service.yaml` | Service that exposes the app inside the cluster. |
| `argocd/staging-application.yaml` | Argo CD Application that watches `deploy/staging/` on `main`, and syncs it to namespace `staging` with automated sync, prune, and self-heal. |
| `poc2/applicationset/github-secret.md` | Instructions for creating the read-only GitHub token and Kubernetes Secret. Never put the real token in a repository file. |
| `argocd/pr-previews.yaml` | ApplicationSet with the GitHub `pullRequest` generator, `preview` label filter, 60-second polling, `pr-{{.number}}` destination, and namespace creation/tracking configuration. |
| `preview.sh` | Optional demo helper. Finds open preview PRs, updates the replica count in the tracked staging manifest, pushes that change to `main`, waits for the selected preview workload, and opens the Argo CD dashboard. |
| `poc2/README.md` and `poc2/demo/` | POC documentation, test instructions, and troubleshooting notes. |

**Important:** `preview.sh` is not a passive status command. It changes `deploy/staging/deployment.yaml`, commits tracked changes, and pushes to `main`. Review the script before running it, and commit or stash unrelated tracked changes first. The cluster deployment is still performed by Argo CD pulling the Git change; the script itself does not run `kubectl apply` on the application Deployment.

## 5. Step-by-step instructions

### Step 1: Organize Your Git Folder Structure

- In your GitHub test repository, create a folder `deploy/staging/` containing your simple Kubernetes `Deployment` and `Service` YAML files for the `demo-app` signed image from POC 1.

### Step 2 — Install Argo CD inside the existing kind cluster and set up staging auto-sync

**Understand where Argo CD runs**

Argo CD is not another application installed beside kind on your laptop. **kind is the local Kubernetes cluster, and Argo CD is installed inside that cluster**, in its own `argocd` namespace. It runs alongside the application workloads and watches GitHub for changes.

- **kind:** creates and runs the local Kubernetes cluster.
- **Argo CD:** runs inside the kind cluster and pulls deployment configuration from Git, then synchronizes the cluster.
- **Kyverno:** the POC 1 policy tool also runs inside the cluster and continues enforcing the signed-image policy.

The commands below install Argo CD into the existing `kind-signing-demo` cluster. They do not install a separate Argo CD application on your laptop.

**Step 1: Select the existing POC 1 cluster**

Run these commands from the root folder of your `demo-app` repository:

```bash
kubectl config use-context kind-signing-demo
kubectl get nodes
```

Confirm that the existing cluster is selected and its node is Ready.

**Step 2: Create the Argo CD namespace**

Argo CD must be installed into a Kubernetes namespace. Create the `argocd` namespace first:

```bash
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
```

**Step 3: Install Argo CD in the cluster**

```bash
kubectl apply --server-side -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
```

**Step 4: Wait for Argo CD to become ready**

```bash
kubectl wait --for=condition=Available deployment --all -n argocd --timeout=300s
```

**Step 5: Verify that Argo CD is running**

```bash
kubectl get pods -n argocd
```

The Argo CD pods should show Running or Completed. Wait for the pods to become ready before continuing.

**Step 6: Register the staging Application with Argo CD**

Now that Argo CD is installed and running, apply the staging Application manifest:

```bash
kubectl apply -f argocd/staging-application.yaml
```

This command registers the Application with Argo CD. It does not directly deploy the app. Argo CD reads the Kubernetes manifests from Git and synchronizes them to the cluster.

**Step 7: Verify the staging Application**

```bash
kubectl get applications -n argocd
```

The Application should be named `demo-app-staging`. Wait until its status shows **Synced** and **Healthy**.

It watches:

- Repository: `https://github.com/sumanthcloudm-sudo/demo-app.git`
- Branch: `main`
- Path: `deploy/staging`
- Destination namespace: `staging`
- Automated sync with `prune: true` and `selfHeal: true`

The Application manifest includes `CreateNamespace=true`, so Argo CD creates the `staging` namespace if it does not already exist.

**Step 8: Check the staging application resources**

```bash
kubectl get deployment,service -n staging
kubectl get pods -n staging
```

The staging Deployment and Service should be present, and the application pods should become Ready.

**Step 9: Test staging auto-sync**

1. Make sure `deploy/staging/deployment.yaml` initially has `replicas: 1`.
2. Change the replica count from `1` to `2` in a Git branch.
3. Open a Pull Request and merge it into `main`.
4. Wait for Argo CD to detect the Git change and synchronize the cluster.

**Important:** Do not run `kubectl apply` or `kubectl scale` on the application Deployment for this test. Argo CD must deploy the change by pulling the updated configuration from Git.

Check the result:

```bash
kubectl get deployment demo-app -n staging
kubectl get pods -n staging -l app=demo-app
kubectl get application demo-app-staging -n argocd
```

**Expected result:** The Deployment should show 2 desired replicas and 2 ready replicas. The Argo CD Application should show **Synced** and **Healthy**. This confirms that merging a Git change automatically updates staging through Argo CD.
 
### Step 3 — Configure automatic PR preview environments

This step gives the Argo CD ApplicationSet permission to **read pull requests and their labels** from GitHub. It then uses that information to create one preview Application for each open PR labelled `preview`.

#### 1. Create a read-only GitHub token

Create a fine-grained GitHub Personal Access Token scoped only to `sumanthcloudm-sudo/demo-app`, with:

- Repository **Metadata: Read-only**
- **Pull requests: Read-only**

Do not grant write permissions. The ApplicationSet only needs to discover PRs and read their labels; it does not need to change anything in GitHub. GitHub displays the token once, so copy it securely. Follow `poc2/applicationset/github-secret.md` for the full instructions.

#### 2. Create the Kubernetes Secret

The token must be stored as a Kubernetes Secret in the `argocd` namespace so the ApplicationSet controller can read it. Run these commands in Bash from the root folder of your `demo-app` repository.

**A. Select the POC 1 cluster and check the Argo CD namespace**

```bash
kubectl config use-context kind-signing-demo
kubectl get namespace argocd
```

- `kubectl config use-context kind-signing-demo` switches kubectl to the existing POC 1 kind cluster. This ensures the Secret is created in the correct cluster.
- `kubectl get namespace argocd` checks that the `argocd` namespace exists. It should already exist after Step 2.

**B. Enter the GitHub token securely**

```bash
read -s -p "GitHub read-only PAT: " GITHUB_TOKEN
echo
```

- `read` asks you to enter the token.
- `-s` hides the characters as you type, so the token is not displayed on screen.
- `-p` displays the prompt text.
- `GITHUB_TOKEN` stores the entered token temporarily in a shell variable.
- `echo` moves the cursor to a new line after you press Enter. It does not print the token.

Paste the token at the prompt and press Enter.

**C. Create or update the Kubernetes Secret**

```bash
kubectl create secret generic github-token \
  --namespace argocd \
  --from-literal=token="$GITHUB_TOKEN" \
  --dry-run=client -o yaml | kubectl apply -f -
```

What each part does:

- `kubectl create secret generic github-token` defines a Secret named `github-token`.
- `--namespace argocd` creates it in the `argocd` namespace.
- `--from-literal=token="$GITHUB_TOKEN"` stores the token under the Secret key named `token`.
- `--dry-run=client -o yaml` generates the Secret configuration locally without creating it yet.
- `|` sends that generated configuration to the next command.
- `kubectl apply -f -` creates the Secret or updates it if it already exists. The `-` means read the configuration from the command pipeline.

**D. Clear the temporary token and verify the Secret**

```bash
unset GITHUB_TOKEN
kubectl get secret github-token -n argocd
```

- `unset GITHUB_TOKEN` removes the temporary token variable from your current shell.
- `kubectl get secret github-token -n argocd` confirms that the Secret exists in the `argocd` namespace. It displays Secret metadata, not the token value.

The Secret name and key must match the ApplicationSet configuration exactly:

- Secret: `github-token`
- Key: `token`
- Namespace: `argocd`

Never print, commit, or share the token.
#### 3. Apply and check the ApplicationSet

Apply the ApplicationSet YAML file to the cluster. This registers the PR-preview configuration with the Argo CD ApplicationSet controller:

```bash
kubectl apply -f argocd/pr-previews.yaml
```

Check that the ApplicationSet was created:

```bash
kubectl get applicationset -n argocd
```

View its details and status, including any configuration or GitHub access errors:

```bash
kubectl describe applicationset demo-app-pr-previews -n argocd
```

The ApplicationSet checks GitHub every 60 seconds for open PRs with the exact `preview` label. For each matching PR, it creates an Argo CD Application named `demo-app-pr-<number>` and targets namespace `pr-<number>`. When a PR is closed or no longer matches the label filter, the generated Application is removed; the configured resource finalizer and namespace tracking support cleanup of its managed resources and preview namespace.

### Step 4 — Test and prepare the Day 5 demo

#### Test 1 — Create a preview

**A. Create a Pull Request on GitHub**

1. In your GitHub repository, create a new branch from `main`. You can use any branch name, for example `feature/my-preview-test`.
2. Make a small change in that branch and push it to GitHub.
3. Open a Pull Request from your new branch **into `main`**. You can create the PR using the GitHub website or your usual Git workflow.
4. On the PR page, add the exact label **`preview`**. The branch name does not need to contain the word `preview`; the label is what the ApplicationSet checks.
5. Leave the PR open. The ApplicationSet checks GitHub approximately every 60 seconds and creates a preview Application for each open PR carrying that label.

**B. Run the preview script from IntelliJ IDEA**

1. Open the local `demo-app` project in IntelliJ IDEA.
2. Open the IntelliJ **Terminal** tab. Use a Bash terminal (for example, Ubuntu/WSL2 or Git Bash) and make sure the terminal is in the root folder of the `demo-app` repository.
3. Switch to the `main` branch before running the script. The script checks this and pulls the latest `main`:
   
   ```bash
   git switch main
   git pull --rebase --autostash origin main
   ```

4. Run the script:

   ```bash
   ./preview.sh
   ```

You do **not** need to type the PR number. The script automatically finds the open PRs with the `preview` label, selects the one with the highest PR number by default, and uses that PR number to identify the preview Application and namespace. It then waits for the preview environment and its pods to become ready, starts a local port-forward to Argo CD, and automatically opens the dashboard page for the selected PR in your browser.

For example, if the selected PR is number `42`, the script opens the Argo CD page for `demo-app-pr-42`, and the workload runs in namespace `pr-42`. Your actual PR number will be detected automatically.

**C. Verify the preview**

When the dashboard opens, confirm that the selected Application is **Synced** and **Healthy**. The script also displays the Kubernetes resources in the IntelliJ Terminal. You can check them again using the actual PR number:

```bash
kubectl get application demo-app-pr-<PR_NUMBER> -n argocd
kubectl get pods -n pr-<PR_NUMBER>
kubectl get deployment,service -n pr-<PR_NUMBER>
```

Keep the script running while you use the dashboard; it keeps the local port-forward open until the script exits.

**Expected result:** The ApplicationSet discovers the open, labelled PR and creates its Argo CD Application and `pr-<number>` namespace. The preview workload becomes Ready, and `preview.sh` automatically opens the Argo CD dashboard for the selected PR. Kyverno from POC 1 continues to enforce the signed-image policy.

**Important:** Run `./preview.sh` from the `main` branch, not from the PR feature branch. The script requires GitHub CLI to be authenticated (`gh auth login`) and uses the highest-numbered open PR with the `preview` label if more than one matches.
#### Test 2 — Automatic cleanup

1. Close the Pull Request on GitHub without merging it.
2. Do not run `./preview.sh` again. The ApplicationSet detects the closed PR automatically during its GitHub polling cycle, which runs every 60 seconds.
3. Allow extra time for Argo CD to delete the generated Application, its managed workload, and the preview namespace.
4. Verify in the Argo CD dashboard that the generated PR Application has been removed. Also confirm that the `pr-<number>` namespace and its workload are gone.

**Expected result:** The generated PR Application and its managed workload are deleted, and the `pr-<number>` namespace is removed. The current `argocd/pr-previews.yaml` includes namespace tracking metadata in addition to `CreateNamespace=true`; verify that the namespace itself disappears. Do not manually delete the namespace during the acceptance test.

## 6. Argo CD dashboard

When you run `./preview.sh`, the script starts a local port-forward, finds an available local port, and opens the dashboard page for the selected preview Application. Keep the script running while you use that dashboard; the port-forward is stopped when the script exits.

If you are not using the script, start the port-forward manually in a separate terminal:

```bash
kubectl port-forward -n argocd svc/argocd-server 8080:443
```

Then open:

`https://localhost:8080`

Keep the port-forward terminal open. If your local Argo CD service is configured for HTTP instead, use the service's configured port and matching URL.

For the initial admin password:

```bash
kubectl get secret argocd-initial-admin-secret -n argocd -o jsonpath="{.data.password}" | base64 -d
echo
```

Sign in with username `admin`. Treat the initial password as a secret.

## 7. preview.sh — the execution key

Run `./preview.sh` from the repository's `main` branch after at least one open PR has the `preview` label.

The script:

1. Verifies that the current branch is `main` and pulls the latest `main`.
2. Uses GitHub CLI (`gh`) to find open PRs with the `preview` label.
3. Counts those PRs and selects the newest PR by default (or the PR number supplied as an argument).
4. Changes the `replicas` value in `deploy/staging/deployment.yaml` to the number of open preview PRs.
5. Runs `git add -u`, commits tracked changes if needed, and pushes to `origin main`.
6. Waits for the selected preview Application and namespace, then waits for the expected replica count and Deployment rollout.
7. Displays the preview resources, starts a local Argo CD port-forward, and opens the dashboard for that preview Application.

**Important before running the script:**

- It must be run from the repository on branch `main`.
- GitHub CLI must be installed and authenticated (`gh auth login`).
- It modifies `deploy/staging/deployment.yaml` and can commit/push tracked changes to `main`. Review the diff and commit or stash unrelated tracked changes first.
- It does not run `kubectl apply` to deploy the app. Argo CD observes the Git change and synchronizes the cluster.
- The script uses `powershell.exe` to open the dashboard, so automatic browser opening is intended for Windows with WSL integration. On other systems, use the printed dashboard URL manually.
- The script is a convenience for the demo, not a required part of Argo CD's GitOps reconciliation.

## 8. Demo evidence

This section records the tests previously run. Treat these as historical observations; re-run the steps above to demonstrate the current repository state.

### Example 1 — PR 86, preview created and cleaned up

1. A Pull Request was opened from branch `feat/pr-preview-applicationset` into `main`; GitHub assigned PR number 86.
2. The `preview` label was added to PR 86.
3. After about a minute, the generated Application `demo-app-pr-86` and namespace `pr-86` appeared.
4. The pod in `pr-86` showed Running.
5. PR 86 was closed without merging.
6. After approximately one to two minutes, namespace `pr-86` was gone.

**Recorded result:** preview creation and namespace cleanup worked in that test.

### Example 2 — PR 89, run with preview.sh

1. A second Pull Request was opened and assigned PR number 89.
2. The `preview` label was added to PR 89.
3. `./preview.sh` was run from `main` in the `demo-app` folder.
4. The script found three open preview PRs and selected the newest one, PR 89.
5. It set the staging manifest replica count to 3 because three preview PRs were open.
6. Namespace `pr-89` appeared with three running pods.
7. The script displayed the resources, started the port-forward, and opened the Argo CD dashboard for `demo-app-pr-89`.
8. The Application showed Synced and Healthy.

**Recorded result:** the script selected the newest labeled PR, waited for its preview resources, and opened the dashboard.

## Final result / Definition of Done

- [ ] Argo CD is installed and running in namespace `argocd` in the existing `kind-signing-demo` cluster.
- [ ] The staging Application watches `main/deploy/staging` and deploys to namespace `staging`.
- [ ] Merging a Git change from 1 to 2 replicas results in 2 ready staging replicas within 3 minutes, without a CI `kubectl apply` deployment.
- [ ] The GitHub read-only PAT is stored as Secret `github-token`, key `token`, in namespace `argocd`.
- [ ] The ApplicationSet discovers open PRs labeled `preview` and checks GitHub every 60 seconds.
- [ ] A labeled PR creates `pr-<number>` and a Ready preview workload.
- [ ] Closing the PR removes its generated Application, managed workload, and preview namespace.
- [ ] Kyverno continues enforcing the POC 1 signed-image policy.
- [ ] The Day 5 demo shows staging auto-sync, PR preview creation, and PR cleanup.

