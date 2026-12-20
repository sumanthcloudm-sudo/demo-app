# Test 1 — staging auto-sync after merge

## Before the test

Confirm the staging Application exists and is healthy:

```bash
kubectl get application demo-app-staging -n argocd
kubectl get deployment demo-app -n staging
kubectl get pods -n staging -l app=demo-app
```

The initial desired replica count in `deploy/staging/deployment.yaml` should be **1** before beginning this acceptance test. If it is not 1, set it to 1 in a reviewed Git commit and let Argo CD sync before starting the timed check.

## Perform the test

1. Create a branch and change `replicas: 1` to `replicas: 2` in `deploy/staging/deployment.yaml`.
2. Open a PR and merge it into `main`.
3. Do not run `kubectl apply` or `kubectl scale` for the staging Deployment.
4. Watch Argo CD and Kubernetes:

```bash
kubectl get application demo-app-staging -n argocd -w
kubectl get deployment demo-app -n staging -w
```

In another terminal, check the desired and ready replicas:

```bash
kubectl get deployment demo-app -n staging
kubectl get pods -n staging -l app=demo-app
```

## Pass criteria

Within 3 minutes of the merge:
- Argo CD Application reports **Synced** and **Healthy**.
- Deployment reports **2/2** ready replicas.
- No GitHub Actions workflow deploys the resources with kubectl; Argo CD performs the deployment.

If the check fails, use [troubleshooting](troubleshooting.md).
