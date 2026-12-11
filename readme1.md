# AccIDion – POC 2: GitOps and Automated Preview Environments

## 1. Overview

This Proof of Concept (POC) demonstrates pull-based GitOps deployment using Argo CD and automated pull request preview environments on the existing local Kubernetes `kind` cluster from POC 1.

All implementation scripts, configuration files and repository details are available in the shared folder.

## 2. Implementation Steps

### Step 1 – Organize the Git Repository Structure

**Objective:** Prepare the Git repository with Kubernetes deployment configurations required for GitOps.

**Activities:**

- Organize the Git repository structure.
- Prepare Kubernetes deployment and service configurations.
- Configure the staging deployment directory.
- Commit and push the configuration files to GitHub.

**Configuration Files:**

- `deploy/staging/deployment.yaml`
- `deploy/staging/service.yaml`

**Reference:** Step 1 files and repository details in the shared folder.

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

- `argocd/staging-application.yaml`

**Reference:** Step 2 installation scripts and configuration files in the shared folder.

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

- `argocd/pr-previews.yaml`
- `preview.sh`

**Reference:** Step 3 scripts and configuration files in the shared folder.

## 3. Implementation Reference

| Step | Implementation | Location |
|---|---|---|
| Step 1 | Git repository setup | Shared folder |
| Step 2 | Argo CD installation and staging auto-sync | Shared folder |
| Step 3 | ApplicationSet and preview environments | Shared folder |
| Automation | Preview environment automation script | Shared folder |
| Repository | GitHub source repository | Shared folder |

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

All deliverables are maintained in the shared folder for implementation, verification and demonstration.
