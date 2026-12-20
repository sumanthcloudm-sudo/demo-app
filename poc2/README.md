# POC 2 — GitOps with Argo CD and PR Preview Environments

This folder contains the Argo CD configuration, setup notes, and demo checks for POC 2.

## Source-of-truth layout

The assignment requires the staging manifests at the repository root under `deploy/staging/`. Keep that path unchanged because both Argo CD Applications below read it directly.

```text
demo-app/
├── deploy/
│   └── staging/
│       ├── deployment.yaml       # Staging desired state (required path)
│       └── service.yaml
├── argocd/
│   └── staging-application.yaml  # Existing staging Application manifest
└── poc2/
    ├── README.md
    ├── argocd/
    │   ├── install.md
    │   └── application.yaml      # Copy of the staging Application for this POC folder
    ├── applicationset/
    │   ├── preview-appset.yaml
    │   └── github-secret.md
    └── demo/
        ├── test-staging.md
        ├── test-preview.md
        ├── test-cleanup.md
        └── troubleshooting.md
```

## Task mapping

1. **Staging GitOps:** Argo CD watches `deploy/staging/` on `main` and automatically syncs to namespace `staging`.
2. **Auto-sync:** automated sync, pruning, and self-healing are enabled. A merged replica change from 1 to 2 is the acceptance test.
3. **PR preview:** the ApplicationSet GitHub pull-request generator selects open PRs with the `preview` label and checks every 60 seconds.
4. **Cleanup:** when a PR is closed or loses the `preview` label, its generated Argo CD Application is removed; the Application finalizer cascades deletion to the preview resources.

## Important operating rules

- Reuse the POC 1 cluster context `kind-signing-demo`; do not create another cluster.
- Argo CD pulls manifests from Git. GitHub Actions must not run `kubectl apply` to deploy staging or preview workloads.
- The PAT is a local Kubernetes Secret in namespace `argocd`; never commit the token.
- The preview Application reads the same `deploy/staging/` directory from the PR head commit. A PR must therefore include that directory.
- The image remains digest-pinned to the POC 1 signed GHCR image so Kyverno can continue enforcing the POC 1 signature policy.

## Run order

1. Follow [Argo CD installation](argocd/install.md).
2. Apply [the staging Application](argocd/application.yaml).
3. Create the GitHub token Secret using [the Secret instructions](applicationset/github-secret.md).
4. Apply [the PR preview ApplicationSet](applicationset/preview-appset.yaml).
5. Run the checks in [demo/](demo/).

See the official [Argo CD Pull Request Generator documentation](https://argo-cd.readthedocs.io/en/stable/operator-manual/applicationset/Generators-Pull-Request/) for supported GitHub generator fields.
