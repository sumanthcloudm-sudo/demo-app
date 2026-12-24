# POC 4 — OpenTofu, Checkov and WORM Audit Protection

## 1. Overview

**Objective:** Demonstrate two local security controls for AccIDion without creating cloud resources or using a paid AWS account.

| Workstream | What it proves | Main files |
|---|---|---|
| **B7 — IaC security gate** | Checkov blocks an intentionally insecure infrastructure configuration and accepts the secured configuration. OpenTofu state and plan encryption are configured locally. | `insecure/main.tf`, `tofu/main.tf`, `tofu/encryption.tf`, `security-scan.sh`, `gate.sh` |
| **B5 — WORM audit anchor** | MinIO stores an audit-hash object under Object Lock COMPLIANCE retention. The verification script checks the retained anchor, rejects a delete attempt, and detects a changed audit record. | `docker-compose.yml`, `minio-setup.sh`, `secure/audit-record.json`, `secure/audit-hash.json`, `secure/verify-worm.sh` |

**Important scope boundary:** Checkov performs static analysis of the Terraform-compatible configuration. The AWS S3 resources are examples only; this POC does not run `tofu apply` against AWS. MinIO is the local S3-compatible service used for the WORM demonstration.

### Repository and folder layout

Repository: [demo-app](https://github.com/sumanthcloudm-sudo/demo-app)

POC folder: [poc-4](https://github.com/sumanthcloudm-sudo/demo-app/tree/main/poc-4)

The GitHub POC folder contains these main files and folders:

```text
poc-4/
├── docker-compose.yml      # Runs the local MinIO service
├── gate.sh                 # Main entry point for the security gate
├── security-scan.sh        # Runs the Checkov negative and positive tests
├── minio-setup.sh          # Creates the Object-Locked bucket and retention rule
├── insecure/               # Intentionally insecure IaC test configuration
├── tofu/                   # Secured OpenTofu configuration and encryption settings
└── secure/                 # Audit record, hash anchor and WORM verification script
```

**Local-only evidence:** Your Ubuntu working directory may also contain `state-test/`, `reports/`, `fail-report.txt` and `pass-report.txt`. These are not currently listed in the GitHub POC folder. Keep generated state, plans, credentials and passphrases out of Git.

### Execution flow

1. Install the local prerequisites.
2. Configure and verify OpenTofu state encryption.
3. Run `./gate.sh`: the insecure example must be blocked and the secured example must pass.
4. Start MinIO and configure the Object-Locked bucket.
5. Run `./secure/verify-worm.sh` to verify the anchor, attempt deletion, and detect tampering.
6. Present the evidence in the 10-minute demo.

**Expected final result:** B7 is demonstrated by the Checkov fail/pass gate; B5 is demonstrated by the retained MinIO audit-hash version and the successful integrity/tamper checks.

---
## 2. Fresh Ubuntu/WSL installation — commands in order

Use Ubuntu 24.04 LTS (64-bit), including Ubuntu on WSL2. Complete each numbered step in order. Run every command separately.

### Step 1 — Install basic tools

**1.1 Update Ubuntu**
```bash
sudo apt update
```

**1.2 Install Git**
```bash
sudo apt install -y git
```

**1.3 Install Python, pip, and virtual-environment support**
```bash
sudo apt install -y python3 python3-pip python3-venv
```

**1.4 Install jq**
```bash
sudo apt install -y jq
```

**1.5 Install curl, wget, certificates, and archive utilities**
```bash
sudo apt install -y curl wget ca-certificates gnupg lsb-release unzip
```

**1.6 Install SHA-256 utility**
```bash
sudo apt install -y coreutils
```

**1.7 Verify basic tools**
Run each separately:
```bash
git --version
```
```bash
python3 --version
```
```bash
python3 -m pip --version
```
```bash
jq --version
```
```bash
sha256sum --version
```

### Step 2 — Install Docker Engine and Docker Compose

**2.1 Create Docker key directory**
```bash
sudo install -m 0755 -d /etc/apt/keyrings
```

**2.2 Download Docker signing key**
```bash
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
```

**2.3 Set key permissions**
```bash
sudo chmod a+r /etc/apt/keyrings/docker.asc
```

**2.4 Add Docker APT repository**
```bash
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
```

**2.5 Update package list**
```bash
sudo apt update
```

**2.6 Install Docker Engine and Compose plugin**
```bash
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
```

**2.7 Start Docker**
```bash
sudo systemctl enable --now docker
```

On WSL, if systemd is not enabled, use Docker Desktop with WSL2 integration or the Docker service configured for your WSL environment.

**2.8 Verify Docker**
```bash
sudo docker --version
```

**2.9 Verify Docker Compose**
```bash
sudo docker compose version
```

Use `sudo` before Docker commands if your Ubuntu user does not have Docker group access. Docker group membership grants root-level privileges.

### Step 3 — Verify OpenTofu

OpenTofu was installed using `sudo apt install -y tofu`. Check the existing installation first. Do not reinstall it if it is already working.

**3.1 Check OpenTofu version**
```bash
tofu version
```

**3.2 Confirm command path**
```bash
command -v tofu
```

If the command is missing, follow https://opentofu.org/docs/intro/install/ and then run:
```bash
sudo apt update
```
```bash
sudo apt install -y tofu
```

### Step 4 — Verify Checkov

Checkov is already installed in the current Ubuntu environment. Verify the executable used by the POC:

```bash
~/.local/bin/checkov --version
```

Confirm its location:

```bash
which checkov
```

If `which checkov` does not return `/home/<your-user>/.local/bin/checkov`, use the explicit `~/.local/bin/checkov` path in Section 3. Do not run `source ~/poc4-checkov/bin/activate` unless you have actually created that virtual environment.

### Step 5 — Install AWS CLI version 2

AWS CLI sends S3-compatible commands to local MinIO. An AWS account is not required.

**5.1 Download 64-bit Intel/AMD installer**
```bash
curl -fsSLO https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip
```

**5.2 Extract installer**
```bash
unzip -q awscli-exe-linux-x86_64.zip
```

**5.3 Install AWS CLI**
```bash
sudo ./aws/install
```

**5.4 Remove installer files**
```bash
rm -rf aws awscli-exe-linux-x86_64.zip
```

**5.5 Verify AWS CLI**
```bash
aws --version
```

For ARM64 Linux, use the ARM installer from https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html.

### Final installation check

Run each command separately:
```bash
git --version
```
```bash
python3 --version
```
```bash
tofu version
```
```bash
checkov --version
```
```bash
sudo docker --version
```
```bash
sudo docker compose version
```
```bash
mc --version
```
```bash
aws --version
```
```bash
jq --version
```
```bash
sha256sum --version
```

The MinIO setup script requires the MinIO Client command `mc`. Since its installation procedure is intentionally kept out of this README, confirm it is already available with `mc --version` before continuing. If it is missing, install it using the official MinIO Client documentation: https://min.io/docs/minio/linux/reference/minio-mc.html.\n\nAfter these checks pass, continue to Section 3.

---



## 3. B7 — OpenTofu configuration and Checkov security gate

This test demonstrates that Checkov blocks an intentionally insecure configuration and passes the secured configuration. Checkov scans the files locally; it does not deploy infrastructure or create AWS resources.

**Recommended: run both tests through the main gate script.** From the POC project root, run:

```bash
cd ~/poc-4-iac-worm
chmod +x gate.sh security-scan.sh
./gate.sh
```

`gate.sh` is the main entry point. It calls `security-scan.sh`, which runs Test A (intentionally insecure configuration — must be blocked) and Test B (secured configuration — must pass). The scan script automatically uses `checkov` from your PATH or `~/.local/bin/checkov`, so it works with the user-local installation described above. No virtual-environment activation is needed.

### Test A — Show the insecure configuration

**1. Go to the insecure configuration folder**

```bash
cd ~/poc-4-iac-worm/insecure
```

**2. Display the configuration**

```bash
cat main.tf
```

This file is intentionally insecure. It is used only to demonstrate that Checkov detects security findings.

**3. Run Checkov — expected to fail**

```bash
~/.local/bin/checkov -d .
```

Expected result: Checkov reports security findings in the insecure configuration. This is the expected negative test.

### Test B — Show the secured configuration

**4. Go to the secured OpenTofu configuration folder**

```bash
cd ~/poc-4-iac-worm/tofu
```

**5. Display the secured configuration**

```bash
cat main.tf
```

This file contains the security settings that Checkov evaluates.

**6. Run Checkov — expected to pass**

```bash
~/.local/bin/checkov -d .
```

Expected result: Checkov reports zero failed checks for the secured configuration (based on the checks configured in this POC).

### OpenTofu local state encryption

The Checkov tests above scan the infrastructure configuration. They do not test state encryption.

To inspect the OpenTofu encryption configuration, return to the project directory and display the encryption file:

```bash
cd ~/poc-4-iac-worm
```

```bash
cat tofu/encryption.tf
```

The encryption passphrase must be supplied locally using the environment variable expected by the configuration. Do not place the passphrase, generated state, or plan files in Git. Demonstrate the actual state-encryption test separately using the files and procedure in `state-test/`.

**Important:** Do not run `tofu apply` against AWS for this local POC. These AWS-style resource configurations are examples for Checkov static analysis only. A valid Test A failure must be caused by Checkov security findings, not a missing executable, parser error, or other command failure.


## 4. B5 — Start MinIO and verify Object Lock and bucket versioning

Run these commands from the POC project root.

### Step 1 — Enter the POC directory

```bash
cd ~/poc-4-iac-worm
```

### Step 2 — Set the local MinIO demo credentials

For this isolated local POC, set the demo credentials below. Keep these variables in the same terminal session when you run Docker Compose and the MinIO setup commands.

```bash
export MINIO_ROOT_USER='minioadmin'
export MINIO_ROOT_PASSWORD='minioadmin123'
```

These are public, demo-only credentials. Do not reuse them outside this local POC, and do not expose MinIO ports to an untrusted network.

### Step 3 — Confirm the MinIO setup files exist

```bash
ls -l docker-compose.yml minio-setup.sh
```

If either file is missing, stop and restore it from the GitHub `poc-4/` folder before continuing.

### Step 4 — Start the MinIO container

```bash
docker compose up -d
```

### Step 5 — Create the Object-Locked bucket and set default retention

The setup script uses `mc` to create the bucket with Object Lock and configure one-day COMPLIANCE default retention.

```bash
chmod +x minio-setup.sh
```

```bash
./minio-setup.sh
```

Expected setup result: bucket `accidion-audit-worm` is ready with Object Lock enabled and default retention set to COMPLIANCE for one day.

After setup, run the verification checks below.

### Step 1 — Confirm the MinIO container is running

```bash
docker ps
```

Find the MinIO container in the output and confirm that its status is `Up`. If it is not listed, check the Docker Compose startup and container logs before continuing.

### Step 2 — Verify that MinIO has the bucket

```bash
aws --endpoint-url http://localhost:9000 s3api list-buckets
```

Expected result: the bucket list includes `accidion-audit-worm`.

### Step 3 — Verify Object Lock configuration

```bash
aws --endpoint-url http://localhost:9000 s3api get-object-lock-configuration --bucket accidion-audit-worm
```

Expected result: Object Lock is enabled. The bucket's default retention rule should show `COMPLIANCE` mode and `Days: 1`.

### Step 4 — Verify bucket versioning

```bash
aws --endpoint-url http://localhost:9000 s3api get-bucket-versioning --bucket accidion-audit-worm
```

Expected result: the output shows `"Status": "Enabled"`.

### MinIO credentials note

The AWS CLI must use the local MinIO access key and secret key. The WORM verification script reads these credentials directly from the running MinIO container. For the manual AWS CLI checks, export them in the same shell: `export AWS_ACCESS_KEY_ID="$MINIO_ROOT_USER"` and `export AWS_SECRET_ACCESS_KEY="$MINIO_ROOT_PASSWORD"`. Keep the generated credentials private and restrict MinIO ports to localhost; do not expose them to an untrusted network. If a command returns an authentication error, check that the exported values match the running container. An authentication or connection error is not evidence that Object Lock is enabled.

These commands inspect the bucket configuration. The separate WORM verification script is used to test whether a retained object version is actually protected against deletion and whether audit-record tampering is detected.


### Step 5 — Run the WORM verification script

From the POC project root, run:

```bash
cd ~/poc-4-iac-worm
```

```bash
./secure/verify-worm.sh
```

The script verifies the audit record against its SHA-256 hash, uploads the hash anchor to MinIO, attempts to delete the retained object version, retrieves and checks the stored anchor, and tests whether a modified temporary copy is detected.

#### Expected terminal output and simple explanation

| Terminal output | Simple explanation |
|---|---|
| `PASS: Original audit record hash verified` | The original audit record matches its saved hash. |
| `Uploaded audit anchor, version: ...` | The hash anchor was uploaded to MinIO and received an object version ID. |
| `PASS: WORM blocked deletion` | MinIO rejected the deletion attempt for the retained object version. |
| `PASS: Original WORM anchor unchanged` | The anchor retrieved from MinIO matches the uploaded anchor. |
| `PASS: Original record verified against MinIO anchor` | The original audit record matches the hash retrieved from MinIO. |
| `PASS: Tampering detected against MinIO anchor` | A modified temporary copy has a different hash and fails the integrity check. |

A successful run should finish with:

```text
ALL WORM VERIFICATION TESTS PASSED
```

**Evidence requirement:** The deletion test proves WORM protection only when the delete request is rejected because that exact object version is under active COMPLIANCE retention. A network, authentication, or unrelated command error is not a successful WORM test.


### Step 6 — Open MinIO Console

URL: http://127.0.0.1:9001/browser

Username: `minioadmin`

Password: `minioadmin123`

**Security note:** These credentials are public and intended only for this isolated local POC. Do not reuse them elsewhere. Keep MinIO ports restricted to localhost and change the credentials before exposing MinIO to any network.


---

## 5. 10-minute manager demonstration

Keep the terminal visible and run the demonstrations in this order.

| Time | Demonstration | Evidence to show |
|---|---|---|
| 0:00–1:00 | Introduce POC 4 and show the project files | `gate.sh`, `security-scan.sh`, `insecure/`, `tofu/`, `secure/`, `docker-compose.yml`, and `minio-setup.sh` |
| 1:00–3:00 | Demonstrate B7 Checkov gate | Test A reports security findings for the insecure configuration; Test B passes the secured configuration |
| 3:00–4:00 | Show OpenTofu state/plan encryption configuration | Show `tofu/encryption.tf` and the separate local state-encryption test evidence. Do not display the passphrase or state contents. |
| 4:00–5:00 | Show MinIO and bucket settings | `docker ps`, bucket list, Object Lock COMPLIANCE retention and versioning output |
| 5:00–8:00 | Run WORM verification | `./secure/verify-worm.sh`; show deletion denied, anchor unchanged, original record verified and tampering detected |
| 8:00–9:00 | Show MinIO Console | Open http://127.0.0.1:9001/browser and show the `accidion-audit-worm` bucket |
| 9:00–10:00 | Summarize scope and limitations | B7 and B5 evidence; explain that MinIO is local to the same host, not an independently hosted remote anchor |

### Commands for the demonstration

Run from the project root:

```bash
cd ~/poc-4-iac-worm
```

**B7 — Run the complete Checkov gate (negative and positive tests)**

```bash
cd ~/poc-4-iac-worm
```
```bash
chmod +x gate.sh security-scan.sh
```
```bash
./gate.sh
```

The script runs both tests in order and prints a PASS message for each expected outcome. To inspect the examples individually, use `cat insecure/main.tf` and `cat tofu/main.tf` from the project root.

**B5 — MinIO and WORM evidence**

```bash
docker ps
```
```bash
aws --endpoint-url http://localhost:9000 s3api list-buckets
```
```bash
aws --endpoint-url http://localhost:9000 s3api get-object-lock-configuration --bucket accidion-audit-worm
```
```bash
aws --endpoint-url http://localhost:9000 s3api get-bucket-versioning --bucket accidion-audit-worm
```
```bash
cd ~/poc-4-iac-worm
```
```bash
./secure/verify-worm.sh
```

### Completion evidence

- **B7 — IaC security gate:** Checkov identifies security findings in the intentionally insecure configuration and passes the secured configuration. OpenTofu state and plan encryption is a separate local test; configuration alone is not proof that an encrypted state file was created and verified.
- **B5 — WORM audit anchor:** MinIO bucket Object Lock and COMPLIANCE retention are configured. The verification script checks the original audit hash, uploads and retrieves the anchor, confirms deletion of the retained version is blocked, and detects a modified temporary record.

### Safety and scope

- This is a local-machine POC. MinIO runs in Docker on the same host. It is separate from application files but is not a remote or independently hosted audit destination.
- Do not claim remote-site resilience, host-loss protection or production disaster recovery. Those require a separately administered remote storage destination and tested recovery controls.
- Do not run `tofu apply` against AWS. The AWS-style resources are examples for local Checkov static analysis.
- Do not delete the `minio_data` Docker volume during the demo.
- The MinIO credentials in this README are demo-only. Do not reuse them outside this isolated local POC or expose MinIO ports to an untrusted network.
- Do not commit real credentials, OpenTofu passphrases, state files or saved plans.
- A WORM delete test is valid only when MinIO rejects deletion of the exact retained object version because active COMPLIANCE retention protects it. Network or authentication errors are not proof of WORM protection.
