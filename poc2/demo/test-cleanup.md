# Test 3 — automatic PR preview cleanup

## Perform the test

1. First confirm the preview Application and namespace exist:

```bash
kubectl get application demo-app-pr-<PR_NUMBER> -n argocd
kubectl get all -n pr-<PR_NUMBER>
```

2. Close the Pull Request on GitHub. It does not need to be merged.
3. Wait for the next ApplicationSet polling/reconciliation cycle (normally around 60 seconds; allow a little extra time).
4. Check whether the generated Application, namespace, and workload have been removed:

```bash
kubectl get applications -n argocd
kubectl get namespace pr-<PR_NUMBER>
```

## Pass criteria

- The generated Argo CD Application `demo-app-pr-<PR_NUMBER>` is deleted.
- Its resource finalizer cascades deletion of the Deployment, Service, and pods.
- Namespace `pr-<PR_NUMBER>` is removed after its contents are deleted.

A temporary `NotFound` while Kubernetes finishes namespace deletion is expected. Do not manually delete the namespace during the acceptance test.
