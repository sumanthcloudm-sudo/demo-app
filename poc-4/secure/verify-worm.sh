#!/usr/bin/env bash
set -Eeuo pipefail

: "${MINIO_ROOT_USER:?Export MINIO_ROOT_USER first}"
: "${MINIO_ROOT_PASSWORD:?Export MINIO_ROOT_PASSWORD first}"
command -v mc >/dev/null 2>&1 || { echo "ERROR: mc is required." >&2; exit 127; }
command -v sha256sum >/dev/null 2>&1 || { echo "ERROR: sha256sum is required." >&2; exit 127; }

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
BUCKET="local/accidion-audit-worm"
RECORD="$ROOT/secure/audit-record.json"

mc alias set local http://127.0.0.1:9000 "$MINIO_ROOT_USER" "$MINIO_ROOT_PASSWORD"
HASH="$(sha256sum "$RECORD" | awk '{print $1}')"

cat > "$WORK/audit-hash.json" <<JSON
{
  "tenant": "demo",
  "record_id": "poc4-demo-001",
  "algorithm": "SHA-256",
  "hash": "$HASH"
}
JSON

echo "Uploading audit hash to Object-Locked bucket..."
mc cp "$WORK/audit-hash.json" "$BUCKET/audit-hash.json"

echo "Attempting delete; this must fail during COMPLIANCE retention..."
if mc rm "$BUCKET/audit-hash.json" >"$WORK/delete.log" 2>&1; then
  echo "FAIL: deletion unexpectedly succeeded. Check Object Lock and retention." >&2
  exit 1
fi
cat "$WORK/delete.log"

echo "Downloading retained anchor and checking it is unchanged..."
mc cp "$BUCKET/audit-hash.json" "$WORK/downloaded-audit-hash.json" >/dev/null
cmp -s "$WORK/audit-hash.json" "$WORK/downloaded-audit-hash.json" || {
  echo "FAIL: downloaded WORM anchor differs from uploaded anchor." >&2
  exit 1
}

echo "PASS: deletion was blocked and the original WORM anchor is unchanged."
echo "Audit record SHA-256: $HASH"
echo "Note: Object Lock retains protected object versions. A PUT to the same key may create a new version; this test proves delete protection, not overwrite rejection."
