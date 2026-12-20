# POC 2 troubleshooting

## Argo CD pods are not Ready

```bash
kubectl get pods -n argocd -o wide
kubectl get events -n argocd --sort-by=.lastTimestamp
kubectl describe pod -n argocd <pod-name>
```

Check Docker resources, cluster health, and image-pull errors before reinstalling anything.

## Staging Application is not Synced or Healthy

```bash
kubectl get application demo-app-staging -n argocd -o yaml
kubectl describe application demo-app-staging -n argocd
kubectl get deployment,service,pods -n staging
```

Check the repository URL, branch `main`, path `deploy/staging`, destination namespace `staging`, and YAML validity.

## PR preview Application is not generated

```bash
kubectl get applicationset demo-app-pr-previews -n argocd -o yaml
kubectl describe applicationset demo-app-pr-previews -n argocd
kubectl get secret github-token -n argocd
kubectl logs -n argocd deployment/argocd-applicationset-controller --since=10m
```

Check that the PR is open, targets the expected repository, has the exact `preview` label, and that the PAT has repository Metadata and Pull requests read-only permissions. Do not print or share the Secret data.

## Preview pod is rejected by Kyverno

The POC 1 Kyverno policy enforces a trusted signature for the POC 1 image pattern. Ensure the PR manifest uses the existing digest-pinned image produced and signed by the trusted POC 1 GitHub Actions workflow. Do not weaken or bypass the admission policy for this POC.

```bash
kubectl describe pod -n pr-<PR_NUMBER> <pod-name>
kubectl get events -n pr-<PR_NUMBER> --sort-by=.lastTimestamp
kubectl get clusterpolicy
```

## Preview namespace remains after PR closure

```bash
kubectl get applicationset demo-app-pr-previews -n argocd
kubectl get application demo-app-pr-<PR_NUMBER> -n argocd -o yaml
kubectl get namespace pr-<PR_NUMBER>
```

Check ApplicationSet controller logs and confirm the generated Application has the resource finalizer `resources-finalizer.argocd.argoproj.io`. Allow the controller and Kubernetes namespace deletion to finish before intervening.

## Wrong Kubernetes context

```bash
kubectl config current-context
kubectl config use-context kind-signing-demo
```

Do not create a second cluster for POC 2.
