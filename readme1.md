# AccIDion – POC 2: GitOps and Automated Preview Environments

## 1. Overview

This Proof of Concept (POC) demonstrates pull-based GitOps deployment using Argo CD and automated pull request preview environments on the existing local Kubernetes `kind` cluster from POC 1.

Implementation files and the automation script are available in the [GitHub repository](https://github.com/sumanthcloudm-sudo/demo-app). Direct file links are listed below.

## 2. Implementation Steps

### Step 1 – Organize the Git Repository Structure

**Objective:** Prepare the Git repository with Kubernetes deployment configurations required for GitOps.

**Activities:**

- Organize the Git repository structure.
- Prepare Kubernetes deployment and service configurations.
- Configure the staging deployment directory.
- Commit and push the configuration files to GitHub.

**Configuration Files:**

- [deploy/staging/deployment.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/deploy/staging/deployment.yaml)
- [deploy/staging/service.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/deploy/staging/service.yaml)

**Reference:** [Staging manifests](https://github.com/sumanthcloudm-sudo/demo-app/tree/main/deploy/staging).

### Step 2 – Install Argo CD and Configure Staging Auto-Sync

**Objective:** Implement automated pull-based deployment from GitHub to the Kubernetes cluster.

**Activities:**

- Install Argo CD in the existing `kind` cluster.
- Configure GitHub repository connectivity.
- Configure the staging application.
- Enable automatic synchronization, pruning and self-healing.
- Verify application deployment and Pod readiness.
- Access the Argo CD dashboard.

**Configuration File:**

- [argocd/staging-application.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/argocd/staging-application.yaml)

**Reference:** [argocd/staging-application.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/argocd/staging-application.yaml).

### Step 3 – Configure Automated PR Preview Environments

**Objective:** Automatically provision and clean up temporary preview environments based on GitHub pull requests.

**Activities:**

- Configure Argo CD ApplicationSet.
- Configure the Pull Request Generator.
- Identify open pull requests with the `preview` label.
- Automatically create isolated preview environments.
- Verify application deployment and Pod readiness.
- Automatically remove preview applications and resources when pull requests are closed.
- Verify the configured namespace cleanup mechanism.

**Configuration and Automation Files:**

- [argocd/pr-previews.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/argocd/pr-previews.yaml)
- [preview.sh](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/preview.sh)

**Reference:** [argocd/pr-previews.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/argocd/pr-previews.yaml) and [preview.sh](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/preview.sh).

The ApplicationSet polls GitHub every 60 seconds for open PRs labeled `preview`. Preview namespaces use the format `pr-<number>` and deploy the signed application configuration from `main`, not unmerged PR code. Namespace tracking metadata and a resource deletion finalizer are configured; automatic namespace deletion must still be validated in the local cluster.

## 3. Implementation Reference

| Step | Implementation | Direct GitHub Link |
|---|---|---|
| Step 1 | Kubernetes Deployment configuration | [deploy/staging/deployment.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/deploy/staging/deployment.yaml) |
| Step 1 | Kubernetes Service configuration | [deploy/staging/service.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/deploy/staging/service.yaml) |
| Step 2 | Argo CD staging application and auto-sync | [argocd/staging-application.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/argocd/staging-application.yaml) |
| Step 3 | ApplicationSet and automatic PR preview environments | [argocd/pr-previews.yaml](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/argocd/pr-previews.yaml) |
| Automation | PR-based replica scaling and deployment automation | [preview.sh](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/preview.sh) |
| Repository | POC source repository | [demo-app](https://github.com/sumanthcloudm-sudo/demo-app) |

## 4. Prerequisites

- Existing `kind` cluster from POC 1
- Docker
- Kubernetes CLI (kubectl)
- Git
- GitHub CLI (gh)
- Bash
- GitHub repository access

## 5. GitOps Workflow

Developer → GitHub Repository → Argo CD → Kubernetes Cluster

Git is maintained as the single source of truth. Argo CD automatically pulls deployment configurations from GitHub and synchronizes the Kubernetes cluster.

GitHub Actions must not directly deploy resources using `kubectl apply`.

## 6. Expected Outcomes

- Automated staging deployment.
- Pull-based GitOps implementation.
- Automated PR preview environment creation.
- Isolated preview namespaces.
- Automatic preview environment cleanup.
- Application health and synchronization verification.
- Reduced manual deployment activities.

## 7. Deliverables

- Git repository structure.
- Kubernetes deployment configurations.
- Argo CD installation and configuration scripts.
- ApplicationSet configuration.
- Preview automation script.
- Implementation documentation.

The YAML manifests and automation script are maintained in the GitHub repository for implementation, verification and demonstration.

## 8. Validation Status

| Task | Status |
|---|---|
| Kubernetes Deployment and Service manifests | Available in GitHub |
| Argo CD staging Application | Available in GitHub |
| ApplicationSet PR preview configuration | Available in GitHub |
| Preview automation script | Published to GitHub |
| Staging auto-sync within three minutes | Local validation required |
| Automatic namespace deletion after PR closure | Local validation required |
| End-to-end demo | Pending final validation |

### Validate automatic PR cleanup

From the repository root, list eligible PRs and existing preview environments:

```bash
gh pr list --state open --label preview
kubectl get applications -n argocd
kubectl get namespaces
```

Close a disposable test PR (replace `78` with its actual number):

```bash
gh pr close 78
```

Monitor reconciliation in separate terminals:

```bash
kubectl get applications -n argocd -w
kubectl get namespaces -w
```

Verify that the namespace is removed automatically:

```bash
kubectl get namespace pr-78
```

Expected result: `NotFound`. Do not manually delete the namespace during this test. The generator polls every 60 seconds; resource cleanup may take additional time.
