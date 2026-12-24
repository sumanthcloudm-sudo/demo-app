#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
INSECURE_DIR="$ROOT/insecure"
SECURE_DIR="$ROOT/tofu"

CHECKOV_BIN="$(command -v checkov || true)"
if [[ -z "$CHECKOV_BIN" && -x "$HOME/.local/bin/checkov" ]]; then
  CHECKOV_BIN="$HOME/.local/bin/checkov"
fi
if [[ -z "$CHECKOV_BIN" ]]; then
  echo "ERROR: Checkov is not installed or not on PATH." >&2
  echo "Install it with: python3 -m pip install --user checkov" >&2
  echo "Then verify with: ~/.local/bin/checkov --version" >&2
  exit 127
fi
echo "Using Checkov: $CHECKOV_BIN"

echo "=== Test A: intentionally insecure Terraform must FAIL ==="
set +e
"$CHECKOV_BIN" -d "$INSECURE_DIR" --framework terraform
insecure_status=$?
set -e
if [[ $insecure_status -eq 0 ]]; then
  echo "ERROR: insecure configuration unexpectedly passed Checkov." >&2
  exit 1
fi
echo "PASS: Checkov blocked the intentionally insecure configuration."

echo
echo "=== Test B: secured OpenTofu/Terraform configuration must PASS ==="
"$CHECKOV_BIN" -d "$SECURE_DIR" --framework terraform
echo "PASS: secured configuration passed Checkov."
