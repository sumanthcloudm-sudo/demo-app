# Test 2 — create a PR preview environment

## Preconditions

- Argo CD is running in the existing `kind-signing-demo` cluster.
- The `github-token` Secret exists in namespace `argocd`.
- The ApplicationSet `demo-app-pr-previews` has been applied.
- The PR branch contains `deploy/staging/deployment.yaml` and `deploy/staging/service.yaml`.
- The repository has a `preview` label available.

## Perform the test

1. Create a new branch with a small change to the sample app's Kubernetes manifests (or a harmless annotation change).
2. Open a Pull Request against `main`.
3. Add the exact GitHub label **preview** to the open PR.
4. Wait up to approximately 60–120 seconds for the ApplicationSet polling/reconciliation.
5. Inspect generated Applications and namespaces:

```bash
kubectl get applications -n argocd
kubectl get namespace
kubectl get pods -n pr-<PR_NUMBER>
kubectl get deployment,service -n pr-<PR_NUMBER>
```

Replace `<PR_NUMBER>` with the actual pull request number, for example `pr-12`.

## Pass criteria

- Argo CD creates Application `demo-app-pr-<PR_NUMBER>`.
- Kubernetes namespace `pr-<PR_NUMBER>` is created automatically.
- The Deployment and Service from that PR's `deploy/staging/` directory are synchronized into that namespace.
- The sample app pod becomes Ready and Kyverno accepts the digest-pinned POC 1 signed image.

Do not create the namespace or deploy the preview resources manually with kubectl.
