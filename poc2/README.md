# POC 2 — GitOps with Argo CD and PR Preview Environments

## Goal

Use the existing local **kind** cluster from POC 1 to demonstrate GitOps:

- Argo CD watches `deploy/staging/` on branch `main` and deploys the staging app to namespace `staging`.
- A merge that changes the desired replica count from 1 to 2 is deployed by Argo CD within 3 minutes.
- An ApplicationSet discovers open pull requests carrying the exact `preview` label and creates an isolated `pr-<number>` preview namespace.

This POC reuses the POC 1 signed, digest-pinned GHCR image and Kyverno policy. It does not require a second cluster, cloud account, database, or paid service.

## How the pieces work

- **GitHub** stores the desired Kubernetes YAML.
- **Argo CD** compares Git with the cluster and syncs the staging application.
- **ApplicationSet** polls GitHub for matching pull requests and creates one Argo CD Application per matching PR.
- **Kyverno** continues to enforce the POC 1 image-signature policy when preview pods are admitted.

GitHub Actions may build/test images, but must **not** deploy staging or preview workloads using `kubectl apply`. Argo CD is the deployment controller. The one-time `kubectl apply` commands below install/configure Argo CD resources; they are not CI deployment steps.

## Repository paths

```text
demo-app/
├── deploy/
│   └── staging/
│       ├── deployment.yaml
│       └── service.yaml
├── argocd/
│   └── staging-application.yaml
└── poc2/
    ├── README.md
    ├── applicationset/
    │   ├── preview-appset.yaml
    │   └── github-secret.md
    └── demo/
        ├── test-staging.md
        ├── test-preview.md
        ├── test-cleanup.md
        └── troubleshooting.md
```

The staging Application reads the repository-root path `deploy/staging/`. Keep that path unchanged.

## Prerequisites

Run the commands below in **Ubuntu / Ubuntu on WSL2 (Bash)**, with Docker Engine, `kubectl`, `kind`, and Git installed. POC 1's kind cluster and Kyverno policy must already be working.

Check the tools and cluster:

```bash
docker version
kubectl version --client
kind version
kubectl config use-context kind-signing-demo
kubectl config current-context
kubectl get nodes
kubectl get clusterpolicy
```

The current context must be `kind-signing-demo`. Do not create another kind cluster for POC 2.

## Step 1 — Install Argo CD

Create the namespace and install the stable Argo CD manifests into the existing cluster:

```bash
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply --server-side -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl wait --for=condition=Available deployment --all -n argocd --timeout=300s
kubectl get pods -n argocd
```

All Argo CD pods should become Ready. If not, see [troubleshooting](demo/troubleshooting.md).

To open the Argo CD API/UI locally, run this in a separate terminal:

```bash
kubectl port-forward svc/argocd-server -n argocd 8080:443
```

Open `https://localhost:8080` in your browser. For the initial admin password:

```bash
kubectl get secret argocd-initial-admin-secret -n argocd -o jsonpath="{.data.password}" | base64 -d
echo
```

Sign in with username `admin`. Treat the initial password as a secret and change it after first login if you keep using the installation.

## Step 2 — Configure staging GitOps

The Application manifest is already stored at `argocd/staging-application.yaml`. Apply it once as the cluster operator:

```bash
kubectl apply -f argocd/staging-application.yaml
kubectl get application demo-app-staging -n argocd
kubectl get deployment,service -n staging
kubectl get pods -n staging -l app=demo-app
```

The Application points to:

- Repository: `https://github.com/sumanthcloudm-sudo/demo-app.git`
- Branch: `main`
- Path: `deploy/staging`
- Destination namespace: `staging`
- Automated sync: enabled, with `prune: true` and `selfHeal: true`
- `CreateNamespace=true`: creates `staging` if it does not exist

### Test 1 — prove GitOps auto-sync

The acceptance test starts with `replicas: 1`. **The current committed staging Deployment has been observed with `replicas: 3`; set it to 1 in a reviewed Git commit and wait for Argo CD to sync before starting this test.**

1. Create a branch and change `replicas: 1` to `replicas: 2` in `deploy/staging/deployment.yaml`.
2. Open a pull request and merge it into `main`.
3. Do not run `kubectl apply` or `kubectl scale` on the staging Deployment.
4. Watch Argo CD and Kubernetes:

```bash
kubectl get application demo-app-staging -n argocd -w
kubectl get deployment demo-app -n staging -w
```

**Pass:** within 3 minutes of the merge, the Application is **Synced** and **Healthy**, and the Deployment has **2/2** ready replicas. Argo CD—not a GitHub Actions deployment command—made the change.

Detailed steps: [demo/test-staging.md](demo/test-staging.md).

## Step 3 — Configure PR preview environments

### Create a read-only GitHub token

Create a fine-grained GitHub Personal Access Token scoped only to `sumanthcloudm-sudo/demo-app`, with:

- Repository **Metadata: Read-only**
- **Pull requests: Read-only**

Do not grant Contents write, Actions write, Administration, or other permissions for this discovery task. Follow [applicationset/github-secret.md](applicationset/github-secret.md) to create the Kubernetes Secret locally. The token must be stored as Secret `github-token`, key `token`, in namespace `argocd`. Never commit or print the token.

### Apply the ApplicationSet

```bash
kubectl apply -f poc2/applicationset/preview-appset.yaml
kubectl get applicationset demo-app-pr-previews -n argocd
```

The ApplicationSet is configured to:

- Use the GitHub pull-request generator for `sumanthcloudm-sudo/demo-app`.
- Select open PRs with the exact label `preview`.
- Poll GitHub every 60 seconds.
- Create an Application named `demo-app-pr-<number>`.
- Use the PR head commit and `deploy/staging/` as its source.
- Deploy into namespace `pr-<number>`.
- Enable automated sync, pruning, self-healing, and `CreateNamespace=true`.

### Test 2 — create a preview

1. Create a branch containing `deploy/staging/deployment.yaml` and `deploy/staging/service.yaml` (a harmless manifest annotation change is sufficient).
2. Open a pull request against `main`.
3. Add the exact `preview` label to the open PR.
4. Allow approximately 60–120 seconds for polling and reconciliation.
5. Replace `<PR_NUMBER>` with the pull request number:

```bash
kubectl get applications -n argocd
kubectl get namespace pr-<PR_NUMBER>
kubectl get deployment,service -n pr-<PR_NUMBER>
kubectl get pods -n pr-<PR_NUMBER>
```

**Pass:** Argo CD creates `demo-app-pr-<PR_NUMBER>`, the namespace is created, and the PR's Deployment and Service are synced there. The pod becomes Ready and Kyverno accepts the existing POC 1 signed image digest.

Do not manually create the namespace or deploy preview resources with kubectl.

Detailed steps: [demo/test-preview.md](demo/test-preview.md).

## Step 4 — Test PR cleanup (important namespace caveat)

1. Confirm the generated Application and preview workload exist.
2. Close the pull request (it does not need to be merged).
3. Wait for the next ApplicationSet poll/reconciliation (normally around 60 seconds, allowing extra time).
4. Check:

```bash
kubectl get applications -n argocd
kubectl get namespace pr-<PR_NUMBER>
kubectl get all -n pr-<PR_NUMBER>
```

When a PR no longer matches the generator, its generated Application is removed. The Application resource finalizer cascades deletion of the resources managed by that Application. **However, `CreateNamespace=true` by itself does not guarantee that the generated namespace is deleted.** Argo CD does not normally track a namespace it created this way. The current `poc2/applicationset/preview-appset.yaml` has `CreateNamespace=true` but does not configure namespace tracking/ownership.

Therefore, do not claim the namespace-cleanup acceptance test passes merely because the generated Application and its Deployment/Service disappear. Verify that `pr-<PR_NUMBER>` is actually removed. If it remains, the ApplicationSet needs an explicit namespace lifecycle solution (for example, an appropriately configured `managedNamespaceMetadata` tracking annotation, or a Namespace manifest managed by the Application), followed by a fresh close-PR test. Do not manually delete the namespace during the acceptance test.

Detailed steps: [demo/test-cleanup.md](demo/test-cleanup.md).

## Definition of done

- [ ] Argo CD is running in namespace `argocd` in the existing `kind-signing-demo` cluster.
- [ ] The staging Application watches `main/deploy/staging` and targets namespace `staging`.
- [ ] A Git merge changing replicas from 1 to 2 results in 2/2 ready replicas within 3 minutes, without a CI `kubectl apply` deployment.
- [ ] The ApplicationSet discovers only open PRs labeled `preview`, using the read-only GitHub token and 60-second polling.
- [ ] A labeled PR creates its `pr-<number>` namespace and a Ready preview workload.
- [ ] Closing the PR removes the generated Application and its workload.
- [ ] Namespace deletion is separately verified; if the namespace remains, record the cleanup item as not yet complete and implement/test namespace ownership cleanup.
- [ ] Kyverno continues enforcing the POC 1 signature policy; do not bypass it.

## Historical demo evidence

Earlier POC notes record a preview for PR 86 with a Running pod in `pr-86`, and a PR 89 script run that observed three open preview PRs and three pods. Treat these as **historical observations**, not proof that the current configuration passes every acceptance criterion. Re-run the tests above for the current commit.

## Troubleshooting

See [demo/troubleshooting.md](demo/troubleshooting.md) for Argo CD health, staging sync, PR generator, Kyverno rejection, preview namespace, and wrong-context checks.

## Official documentation

- [Argo CD Pull Request Generator](https://argo-cd.readthedocs.io/en/stable/operator-manual/applicationset/Generators-Pull-Request/)
- [ApplicationSet controller behavior](https://argo-cd.readthedocs.io/en/stable/operator-manual/applicationset/Argo-CD-Integration/)
- [Argo CD Create Namespace sync option and namespace tracking](https://argo-cd.readthedocs.io/en/stable/user-guide/sync-options/)
