# POC 4 — IaC Security Gate and WORM Audit Protection

## 1. GitHub project folder and files

Repository: https://github.com/sumanthcloudm-sudo/demo-app

POC folder: [poc-4](https://github.com/sumanthcloudm-sudo/demo-app/tree/main/poc-4)

The implementation files are organized as follows:

```text
poc-4/
├── insecure/
│   └── main.tf
├── tofu/
│   ├── main.tf
│   └── encryption.tf
├── secure/
│   ├── audit-record.json
│   ├── audit-hash.json
│   └── verify-worm.sh
├── docker-compose.yml
├── minio-setup.sh
├── security-scan.sh
├── gate.sh
└── README.md
```

Key files:
- [Secured OpenTofu configuration](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/poc-4/tofu/main.tf)
- [WORM verification script](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/poc-4/secure/verify-worm.sh)
- [MinIO Docker Compose file](https://github.com/sumanthcloudm-sudo/demo-app/blob/main/poc-4/docker-compose.yml)

## 2. README — exact commands to run

Run the commands below in Ubuntu/WSL from the repository's `poc-4` directory. The Checkov virtual environment is assumed to have been installed as described in the prerequisites.

### 2.1 Enter the project and prepare scripts

```bash
cd ~/demo-app/poc-4
chmod +x gate.sh security-scan.sh minio-setup.sh secure/verify-worm.sh
```

### 2.2 Test A — Checkov blocks insecure IaC

Activate Checkov and run the gate:

```bash
source ~/poc4-checkov/bin/activate
./gate.sh
```

Expected result for the intentionally insecure `insecure/` configuration:

- Checkov reports security findings.
- The gate rejects the insecure configuration.

Expected gate message:

```text
PASS: Checkov blocked the intentionally insecure configuration.
```

### 2.3 Test B — Checkov accepts secured IaC

The same `./gate.sh` run then scans the secured `tofu/` configuration.

Expected result:

- Checkov reports zero failed checks for the secured configuration.
- The gate accepts the secured configuration.

Expected gate message:

```text
PASS: secured configuration passed Checkov.
```

The insecure test must fail because of security findings—not because of a parser, provider, or execution error.

### 2.4 Start local MinIO for WORM audit storage

Set local demo credentials in the terminal. Use a strong password and do not commit it to Git:

```bash
export MINIO_ROOT_USER='poc4admin'
export MINIO_ROOT_PASSWORD='replace-with-a-strong-local-demo-password'
```

Start MinIO and confirm that the container is running:

```bash
docker compose up -d
docker ps
```

Configure the Object-Locked bucket and its one-day COMPLIANCE retention:

```bash
./minio-setup.sh
mc ls local
mc retention info local/accidion-audit-worm
```

Expected configuration:
- Bucket: `accidion-audit-worm`
- Object Lock: enabled
- Default retention: COMPLIANCE, one day

MinIO runs locally. The S3-style Terraform/OpenTofu examples are scanned by Checkov; they are not deployed to AWS.

### 2.5 Test C — WORM blocks deletion and verifies the audit anchor

Check the audit record and its SHA-256 anchor:

```bash
cat secure/audit-record.json
cat secure/audit-hash.json
sha256sum secure/audit-record.json
```

Run the verification script:

```bash
./secure/verify-worm.sh
```

The script uploads the audit hash anchor to MinIO, attempts to delete the retained object version, retrieves the original anchor, verifies the original record, and checks that a tampered temporary copy does not match the stored hash.

Expected successful messages include:

```text
PASS: Original audit record hash verified
PASS: WORM blocked deletion
PASS: Original WORM anchor unchanged
PASS: Original record verified against MinIO anchor
PASS: Tampering detected against MinIO anchor
ALL WORM VERIFICATION TESTS PASSED
```

A connection, authentication, or command error is not proof of WORM protection. The deletion attempt must be denied because the object version is under active COMPLIANCE retention.

## 3. 10-minute screen-share demonstration

Present the tests in this order, as requested.

| Time | Demonstration | What the manager should see |
|---|---|---|
| 0:00–1:00 | Introduce POC 4 and show the project folder/files | IaC gate files, audit files, verification script, and MinIO Compose file |
| 1:00–3:00 | Run `source ~/poc4-checkov/bin/activate` and `./gate.sh` | Test A: insecure configuration is blocked; Test B: secured configuration passes |
| 3:00–4:00 | Show `docker ps` and the MinIO bucket retention | Local MinIO is running; Object Lock and one-day COMPLIANCE retention are configured |
| 4:00–8:00 | Run `./secure/verify-worm.sh` | MinIO denies deletion of the retained audit-hash object version; original anchor verifies; tampering is detected |
| 8:00–10:00 | Summarize the evidence and acceptance results | Checkov fail/pass and WORM deletion protection have both been demonstrated |

## Completion evidence

- **B7 — IaC security gate:** Checkov rejects the insecure configuration and accepts the secured configuration.
- **B5 — WORM audit anchor:** MinIO Object Lock with COMPLIANCE retention prevents deletion of the retained audit-hash object version; the script verifies the original anchor and detects tampering.

## Safety notes

- Do not commit MinIO credentials or the OpenTofu encryption passphrase.
- Do not run `tofu apply` against AWS for this local POC.
- Do not remove the `minio_data` Docker volume during the demonstration.
- COMPLIANCE-retained object versions cannot be deleted before their retention period expires, including by an administrator.
