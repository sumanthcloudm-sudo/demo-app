#!/usr/bin/env bash
set -Eeuo pipefail

: "${MINIO_ROOT_USER:?Export MINIO_ROOT_USER first}"
: "${MINIO_ROOT_PASSWORD:?Export MINIO_ROOT_PASSWORD first}"

command -v mc >/dev/null 2>&1 || {
  echo "ERROR: MinIO Client (mc) is required." >&2
  exit 127
}

mc alias set local http://127.0.0.1:9000 "$MINIO_ROOT_USER" "$MINIO_ROOT_PASSWORD"
mc mb --with-lock --ignore-existing local/accidion-audit-worm
mc retention set --default COMPLIANCE 1d local/accidion-audit-worm

echo "WORM bucket is ready: accidion-audit-worm"
mc retention info local/accidion-audit-worm
