# Install Argo CD in the existing kind cluster

Run these commands from a terminal with Docker, kind, and kubectl installed.

## 1. Start and select the POC 1 cluster

```bash
kind get clusters
kubectl config get-contexts
kubectl config use-context kind-signing-demo
kubectl config current-context
```

Expected current context: `kind-signing-demo`. If that cluster does not appear in `kind get clusters`, stop and recover the POC 1 cluster; do not create a second cluster for this task.

## 2. Create the Argo CD namespace

```bash
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
```

## 3. Install Argo CD

This installs the official stable Argo CD installation manifest into the `argocd` namespace:

```bash
kubectl apply --server-side --force-conflicts -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
```

## 4. Wait for Argo CD components

```bash
kubectl wait --for=condition=Available deployment --all -n argocd --timeout=300s
kubectl get pods -n argocd
kubectl get deployments -n argocd
```

Expected: Argo CD deployments become Available and their pods become Running/Ready. If a deployment does not become Available, inspect it before continuing:

```bash
kubectl describe deployment -n argocd <deployment-name>
kubectl get events -n argocd --sort-by=.lastTimestamp
```

## 5. Apply the staging Application

Once Argo CD is ready, apply the Application manifest from the repository root:

```bash
kubectl apply -f poc2/argocd/application.yaml
kubectl get application -n argocd
kubectl describe application demo-app-staging -n argocd
```

This is a one-time local bootstrap action to register the Argo CD Application. It is not a GitHub Actions deployment step. After registration, Argo CD pulls the desired manifests from GitHub and performs automated reconciliation.

## 6. Optional: open the Argo CD UI locally

In one terminal, start port-forwarding:

```bash
kubectl port-forward svc/argocd-server -n argocd 8080:443
```

Open https://localhost:8080 in a browser. For the initial admin password, run this in another terminal:

```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d; echo
```

Use username `admin`. Change the initial password after logging in. Do not publish the password or include it in Git.

## Notes

- Argo CD is installed inside the existing kind cluster, not on a cloud service.
- Helm is not required for this installation method.
- Argo CD's own installation manifest is fetched from the official Argo CD release channel; check the current stable installation guidance before repeating this in a production environment.
