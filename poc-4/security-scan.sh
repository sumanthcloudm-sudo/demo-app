#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
INSECURE_DIR="$ROOT/insecure"
SECURE_DIR="$ROOT/tofu"

command -v checkov >/dev/null 2>&1 || {
  echo "ERROR: Checkov is not installed. Install with: python -m pip install checkov" >&2
  exit 127
}

echo "=== Test A: intentionally insecure Terraform must FAIL ==="
set +e
checkov -d "$INSECURE_DIR" --framework terraform
insecure_status=$?
set -e
if [[ $insecure_status -eq 0 ]]; then
  echo "ERROR: insecure configuration unexpectedly passed Checkov." >&2
  exit 1
fi
echo "PASS: Checkov blocked the intentionally insecure configuration."

echo
echo "=== Test B: secured OpenTofu/Terraform configuration must PASS ==="
checkov -d "$SECURE_DIR" --framework terraform
echo "PASS: secured configuration passed Checkov."
