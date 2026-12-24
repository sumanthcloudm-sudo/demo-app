#!/usr/bin/env bash
set -Eeuo pipefail

command -v docker >/dev/null 2>&1 || { echo "ERROR: docker is required." >&2; exit 127; }
command -v aws >/dev/null 2>&1 || { echo "ERROR: AWS CLI is required." >&2; exit 127; }
command -v jq >/dev/null 2>&1 || { echo "ERROR: jq is required." >&2; exit 127; }
command -v sha256sum >/dev/null 2>&1 || { echo "ERROR: sha256sum is required." >&2; exit 127; }

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# docker-compose.yml names the MinIO container poc4-minio.
export AWS_ACCESS_KEY_ID="$(docker exec poc4-minio printenv MINIO_ROOT_USER)"
export AWS_SECRET_ACCESS_KEY="$(docker exec poc4-minio printenv MINIO_ROOT_PASSWORD)"
export AWS_DEFAULT_REGION=us-east-1

s3() {
  aws --endpoint-url http://127.0.0.1:9000 s3api "$@"
}

B=accidion-audit-worm
K=audit-hash.json
RECORD=secure/audit-record.json
ANCHOR=secure/audit-hash.json

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== POC 4: WORM Verification ==="

# Check the original record against the committed local hash anchor.
LOCAL_EXPECTED="$(jq -r '.hash' "$ANCHOR")"
ACTUAL="$(sha256sum "$RECORD" | awk '{print $1}')"

if [[ -z "$LOCAL_EXPECTED" || "$LOCAL_EXPECTED" == "REPLACE_WITH_SHA256_OF_AUDIT_RECORD" ]]; then
  echo "ERROR: Update $ANCHOR with the SHA-256 hash of $RECORD first." >&2
  exit 1
fi

if [[ "$LOCAL_EXPECTED" != "$ACTUAL" ]]; then
  echo "FAIL: Original audit record hash mismatch" >&2
  exit 1
fi
echo "PASS: Original audit record hash verified"

# Upload the audit hash to the MinIO Object-Locked bucket.
cp "$ANCHOR" "$TMP/upload-anchor.json"

VID="$(s3 put-object \
  --bucket "$B" \
  --key "$K" \
  --body "$TMP/upload-anchor.json" \
  --query VersionId \
  --output text)"

echo "Uploaded audit anchor, version: $VID"

# Attempt to delete the exact retained version. Compliance mode must deny it.
if OUT="$(s3 delete-object \
  --bucket "$B" \
  --key "$K" \
  --version-id "$VID" 2>&1)"; then
  echo "FAIL: Retained version deletion succeeded" >&2
  exit 1
else
  if grep -qiE 'AccessDenied|ObjectLocked|WORM|retention' <<<"$OUT"; then
    echo "PASS: WORM blocked deletion"
  else
    echo "FAIL: Unexpected deletion error" >&2
    echo "$OUT" >&2
    exit 1
  fi
fi

# Retrieve the exact retained anchor version from MinIO.
s3 get-object \
  --bucket "$B" \
  --key "$K" \
  --version-id "$VID" \
  "$TMP/recovered-anchor.json" >/dev/null

cmp -s "$TMP/upload-anchor.json" "$TMP/recovered-anchor.json" || {
  echo "FAIL: Retrieved MinIO anchor differs from uploaded anchor" >&2
  exit 1
}
echo "PASS: Original WORM anchor unchanged"

# Verify the source audit record against the hash retrieved from MinIO.
EXTERNAL_EXPECTED="$(jq -r '.hash' "$TMP/recovered-anchor.json")"
ACTUAL="$(sha256sum "$RECORD" | awk '{print $1}')"

if [[ "$EXTERNAL_EXPECTED" != "$ACTUAL" ]]; then
  echo "FAIL: Original record does not match MinIO anchor" >&2
  exit 1
fi
echo "PASS: Original record verified against MinIO anchor"

# Simulate tampering on a temporary copy only; never modify the source record.
cp "$RECORD" "$TMP/tampered-record.json"
printf '\n ' >> "$TMP/tampered-record.json"
TAMPERED="$(sha256sum "$TMP/tampered-record.json" | awk '{print $1}')"

if [[ "$TAMPERED" == "$EXTERNAL_EXPECTED" ]]; then
  echo "FAIL: Tampering was not detected" >&2
  exit 1
fi

echo "PASS: Tampering detected against MinIO anchor"
echo "=== ALL WORM VERIFICATION TESTS PASSED ==="
