
#!/bin/bash

set -euo pipefail

# Verify main branch

if [ "$(git branch --show-current)" != "main" ]; then
    echo "Please switch to main branch."
    exit 1
fi

# Pull latest repository changes

git pull --rebase --autostash --quiet origin main

# Automatically detect open preview Pull Requests

PR_NUMBERS=$(gh api --paginate \
    'repos/{owner}/{repo}/pulls?state=open&per_page=100' \
    --jq '.[] | select(any(.labels[]; .name == "preview")) | .number' \
    | sort -nr)

EXPECTED_REPLICAS=$(printf '%s\n' "$PR_NUMBERS" \
    | awk 'NF {count++} END {print count+0}')

if (( EXPECTED_REPLICAS == 0 )); then
    echo "No open preview Pull Requests found."
    exit 1
fi

echo "Open preview PRs: $EXPECTED_REPLICAS"

# Automatically select latest preview PR

PR_NUMBER="${1:-}"

if [ -z "$PR_NUMBER" ]; then
    PR_NUMBER=$(printf '%s\n' "$PR_NUMBERS" | sed -n '1p')
fi

if ! grep -Fxq "$PR_NUMBER" <<< "$PR_NUMBERS"; then
    echo "Invalid or inactive preview Pull Request."
    exit 1
fi

NAMESPACE="pr-$PR_NUMBER"
APP_NAME="demo-app-pr-$PR_NUMBER"

echo "Selected PR: $PR_NUMBER"
echo "Namespace: $NAMESPACE"

# Automatically assign replicas in deployment.yaml

FILE="deploy/staging/deployment.yaml"

if ! grep -Eq '^  replicas:[[:space:]]*[0-9]+[[:space:]]*$' "$FILE"; then
    echo "ERROR: Replica configuration not found."
    exit 1
fi

sed -i -E \
    "s/^  replicas:[[:space:]]*[0-9]+[[:space:]]*$/  replicas: ${EXPECTED_REPLICAS}/" "$FILE"

echo "Automatically assigned replicas: $EXPECTED_REPLICAS"

# Automatically commit and push tracked changes

git add -u

if ! git diff --cached --quiet; then
    git commit --quiet -m "Automatic GitOps deployment update"
fi

git push --quiet origin main

# Detect latest source commit

echo "Detecting latest GitHub commit..."

git fetch --quiet origin main

SOURCE_SHA=$(git rev-parse FETCH_HEAD)
COMMIT_MESSAGE=$(git log -1 --format=%s FETCH_HEAD)

if [[ "$COMMIT_MESSAGE" == "Deploy signed image for "* ]]; then
    SOURCE_SHA=$(git rev-parse FETCH_HEAD^)
fi

echo "Expected source SHA: $SOURCE_SHA"

# Wait for preview environment

echo "Waiting for preview environment..."

DEADLINE=$((SECONDS + 180))

until kubectl get application "$APP_NAME" \
    -n argocd \
    --request-timeout=5s >/dev/null 2>&1 &&
    kubectl get namespace "$NAMESPACE" \
    --request-timeout=5s >/dev/null 2>&1; do

    if (( SECONDS >= DEADLINE )); then
        echo "ERROR: Preview environment not available."
        exit 1
    fi

    sleep 5
done

echo "Preview environment detected!"

# Wait for latest signed deployment and replica count

echo "Waiting for latest signed deployment..."

START_TIME=$SECONDS
DEADLINE=$((SECONDS + 1200))
NEXT_REFRESH=0

while true; do

    # Automatically refresh Argo CD every 15 seconds

    if (( SECONDS >= NEXT_REFRESH )); then

        if kubectl annotate application "$APP_NAME" \
            -n argocd \
            argocd.argoproj.io/refresh=normal \
            --overwrite \
            --request-timeout=5s >/dev/null; then

            echo "Argo CD refresh requested."

        else

            echo "WARNING: Unable to request Argo CD refresh."

        fi

        NEXT_REFRESH=$((SECONDS + 15))

    fi

    # Detect currently deployed source commit

    CURRENT_SHA=$(kubectl get deployment demo-app \
        -n "$NAMESPACE" \
        --request-timeout=5s \
        -o jsonpath='{.spec.template.metadata.annotations.gitops-source-sha}' \
        2>/dev/null || true)

    # Detect currently configured replicas

    CURRENT_REPLICAS=$(kubectl get deployment demo-app \
        -n "$NAMESPACE" \
        --request-timeout=5s \
        -o jsonpath='{.spec.replicas}' \
        2>/dev/null || true)

    # Verify latest signed deployment and replicas

    if [[ "$CURRENT_SHA" == "$SOURCE_SHA" &&
          "$CURRENT_REPLICAS" == "$EXPECTED_REPLICAS" ]]; then
        break
    fi

    # Display deployment progress

    ELAPSED=$((SECONDS - START_TIME))

    echo "Waiting: ${ELAPSED}s | SHA: ${CURRENT_SHA:0:12} | Replicas: ${CURRENT_REPLICAS:-0}/$EXPECTED_REPLICAS"

    # Check deployment timeout

    if (( SECONDS >= DEADLINE )); then

        echo "ERROR: Latest deployment timed out."
        echo "Expected SHA: $SOURCE_SHA"
        echo "Current SHA: ${CURRENT_SHA:-Not available}"
        echo "Expected replicas: $EXPECTED_REPLICAS"
        echo "Current replicas: ${CURRENT_REPLICAS:-Not available}"
        echo "Check GitHub Actions and Argo CD."

        kubectl get application "$APP_NAME" \
            -n argocd || true

        kubectl get pods \
            -n "$NAMESPACE" || true

        exit 1
    fi

    sleep 5

done

echo "Latest signed deployment detected!"
echo "Configured replicas: $CURRENT_REPLICAS"
echo "Deployment synchronization time: $((SECONDS - START_TIME))s"

# Wait for all Pods to become ready

echo "Waiting for all pods to be ready..."

ROLLOUT_START=$SECONDS

kubectl rollout status deployment/demo-app \
    -n "$NAMESPACE" \
    --timeout=300s

echo "Kubernetes rollout time: $((SECONDS - ROLLOUT_START))s"
echo "Preview environment is ready!"
echo ""

# Display Kubernetes resources

kubectl get all -n "$NAMESPACE"

echo ""
echo "Opening AccIDion GitOps Preview Dashboard..."

# Automatically select an available local port

PF_LOG=$(mktemp)

kubectl port-forward -n argocd \
    --address 127.0.0.1 \
    svc/argocd-server :443 >"$PF_LOG" 2>&1 &

PF_PID=$!

# Clean up port forwarding on exit

cleanup() {
    kill "$PF_PID" 2>/dev/null || true
    wait "$PF_PID" 2>/dev/null || true
    rm -f "$PF_LOG"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Detect the assigned dashboard port

PORT=""

for i in {1..30}; do

    if ! kill -0 "$PF_PID" 2>/dev/null; then
        cat "$PF_LOG"
        echo "ERROR: Port forwarding failed."
        exit 1
    fi

    PORT=$(sed -nE \
        's/^Forwarding from 127\.0\.0\.1:([0-9]+).*/\1/p' \
        "$PF_LOG" | sed -n '1p')

    if [ -n "$PORT" ]; then

        if curl -fs --max-time 2 \
            "http://127.0.0.1:$PORT/" -o /dev/null; then

            URL="http://localhost:$PORT/applications/argocd/$APP_NAME"

            cat "$PF_LOG"

            echo "Dashboard URL: $URL"

            powershell.exe -NoProfile \
                -Command "Start-Process '$URL'"

            wait "$PF_PID"
            exit $?
        fi
    fi

    sleep 1
done

cat "$PF_LOG"
echo "ERROR: Dashboard is not reachable."
exit 1




