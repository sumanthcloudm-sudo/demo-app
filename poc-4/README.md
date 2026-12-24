# POC 4 — OpenTofu IaC Security Gates and WORM Audit Anchors

This proof of concept demonstrates two controls from the AccIDion Phase 9 work:

- **B7 — IaC security gates:** use OpenTofu configuration and Checkov to identify insecure infrastructure configuration and verify the secured configuration.
- **B5 — WORM audit anchors:** store an audit-record hash outside the application/database in a MinIO S3-compatible bucket protected by Object Lock.

This is a local-machine demonstration. It does not require AWS or paid cloud services.

## Step 1 — OpenTofu and Checkov

The gate script is used to compare an intentionally insecure configuration with the secured OpenTofu configuration.

From the POC 4 working directory, run:

```bash
./gate.sh insecure
./gate.sh tofu
```

Expected results from the tested local implementation:

- `insecure`: Checkov reports seven failed checks and the gate is blocked.
- `tofu`: Checkov reports zero failed checks and the gate passes.

The secure OpenTofu configuration includes encrypted local state and plan files. The state-encryption passphrase must be supplied locally and must never be committed to Git.

## Step 2 — MinIO WORM audit storage

MinIO runs locally in Docker and provides an S3-compatible endpoint at `http://127.0.0.1:9000`. The demonstration bucket is `accidion-audit-worm`.

The bucket has versioning enabled, Object Lock enabled, and a default one-day COMPLIANCE retention period. The audit record and its SHA-256 anchor are stored as separate JSON files under `secure/`.

Never commit MinIO access keys, secret keys, local environment files, or other credentials.

## Step 3 — Verify retention and tamper detection

Run the verification script from the POC 4 working directory:

```bash
./secure/verify-worm.sh
```

The successful local test demonstrated that:

- the original audit record hash matches its anchor;
- MinIO blocks deletion of the protected WORM object during retention;
- the original anchor remains unchanged; and
- changing the audit record is detected when checked against the hash retrieved from MinIO.

The retention period is a demonstration setting. COMPLIANCE retention cannot be bypassed by an administrator before it expires.

## 10-minute demonstration sequence

1. Show the audit record and its SHA-256 anchor.
2. Run `./gate.sh insecure` and show that the security gate blocks the insecure configuration.
3. Run `./gate.sh tofu` and show that the secured configuration passes.
4. Show the local MinIO container and the `accidion-audit-worm` bucket's Object Lock and retention settings.
5. Run `./secure/verify-worm.sh` and show the deletion-blocked and tamper-detected results.

## Scope and limitations

- Local Docker and MinIO only; no AWS account or paid cloud service.
- No production database, multi-region replication, or remote S3 state.
- This POC demonstrates the security controls; it is not a production deployment blueprint.

## Required tools

- Docker
- OpenTofu
- Checkov
- AWS CLI
- `jq`
- `sha256sum` (provided by the standard core utilities on Linux)

Use the exact scripts and configuration in this repository when running the demonstration. Keep secrets and local state-encryption passphrases outside version control.
