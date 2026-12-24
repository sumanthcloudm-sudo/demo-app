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

```text
poc-4/
├── insecure/
│   └── main.tf                 # Negative Checkov test (must be blocked)
├── tofu/
│   ├── main.tf                 # Secured example infrastructure
│   └── encryption.tf           # OpenTofu local state/plan encryption
├── secure/
│   ├── audit-record.json       # Sample audit event
│   ├── audit-hash.json         # SHA-256 anchor for the audit record
│   └── verify-worm.sh          # WORM, integrity and tamper tests
├── docker-compose.yml          # Local MinIO service and persistent volume
├── minio-setup.sh              # Object-Locked bucket and retention setup
├── security-scan.sh            # Checkov fail/pass test runner
├── gate.sh                     # Single command to run the security gate
└── README.md
```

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

### Step 4 — Install Checkov

**4.1 Create Python virtual environment**
```bash
python3 -m venv ~/poc4-checkov
```

**4.2 Activate environment**
```bash
source ~/poc4-checkov/bin/activate
```

**4.3 Update pip**
```bash
python -m pip install --upgrade pip
```

**4.4 Install Checkov**
```bash
python -m pip install checkov
```

**4.5 Verify Checkov**
```bash
checkov --version
```

Whenever you open a new terminal, activate the environment before running the POC:
```bash
source ~/poc4-checkov/bin/activate
```

### Step 5 — Install MinIO Client (mc)

The MinIO Client creates the bucket and configures Object Lock retention.

**5.1 Download MinIO Client for 64-bit Intel/AMD Linux**
```bash
curl -fL https://dl.min.io/client/mc/release/linux-amd64/mc -o mc
```

**5.2 Make it executable**
```bash
chmod +x mc
```

**5.3 Install it**
```bash
sudo install mc /usr/local/bin/mc
```

**5.4 Remove downloaded file**
```bash
rm mc
```

**5.5 Verify MinIO Client**
```bash
mc --version
```

For ARM64 Linux, use the matching download from https://min.io/docs/minio/linux/reference/minio-mc.html.

### Step 6 — Install AWS CLI version 2

AWS CLI sends S3-compatible commands to local MinIO. An AWS account is not required.

**6.1 Download 64-bit Intel/AMD installer**
```bash
curl -fsSLO https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip
```

**6.2 Extract installer**
```bash
unzip -q awscli-exe-linux-x86_64.zip
```

**6.3 Install AWS CLI**
```bash
sudo ./aws/install
```

**6.4 Remove installer files**
```bash
rm -rf aws awscli-exe-linux-x86_64.zip
```

**6.5 Verify AWS CLI**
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

After these checks pass, continue to Section 3.

---

## 3. POC 4 — exact execution commands

Run these commands from the local project directory shown in the task setup. In the current Ubuntu environment, the working directory is `~/poc-4-iac-worm`. Do not use `~/demo-app/poc-4` unless you have actually cloned the repository at that location.

### Step 1 — Enter the project directory

```bash
cd ~/poc-4-iac-worm
```

### Step 2 — Check the project files

```bash
ls -la
```

Confirm that `gate.sh`, `security-scan.sh`, `insecure/`, `tofu/`, and `secure/` are present.

### Step 2A — Check the state-test directory

The local working folder may also contain `state-test/`. First inspect its contents; do not execute unknown files or delete test state.

```bash
ls -la state-test
```

The `state-test/` directory is separate from the Checkov gate and WORM verification flow. Keep it if it contains your OpenTofu state-encryption test evidence. Do not commit real state files, secrets, or passphrases.

### Step 3 — Make the gate script executable

```bash
chmod +x gate.sh
```

### Step 4 — Make the Checkov scan script executable

```bash
chmod +x security-scan.sh
```

### Step 5 — Make the WORM verification script executable

```bash
chmod +x secure/verify-worm.sh
```

If a command reports that its file does not exist, stop and check the file location with `ls -la` before continuing. Do not run chmod on a file that is not present.

### Step 6 — Activate Checkov

```bash
source ~/poc4-checkov/bin/activate
```

### Step 7 — Run the Checkov scan script directly

This script runs both Checkov tests: the insecure configuration should be blocked, and the secured configuration should pass.

```bash
./security-scan.sh
```

### Step 8 — Run the gate wrapper

`gate.sh` calls `security-scan.sh`. Run it when demonstrating the complete gate entry point.

```bash
./gate.sh
```

**Expected result — Test A:** Checkov finds security issues in the intentionally insecure configuration and the gate reports that it is blocked.

**Expected result — Test B:** Checkov reports zero failed checks for the secured OpenTofu configuration and the gate reports that it passed.

The insecure test must fail because of security findings, not because of a parser, provider, or execution error.

### Step 9 — Set local MinIO demo credentials

Use a strong local demo password. Do not commit credentials to Git.

```bash
export MINIO_ROOT_USER='poc4admin'
```

```bash
export MINIO_ROOT_PASSWORD='replace-with-a-strong-local-demo-password'
```

### Step 10 — Confirm MinIO files are present

```bash
ls -l docker-compose.yml
```

```bash
ls -l minio-setup.sh
```

If either file is missing in your local working directory, retrieve the corresponding file from the [GitHub POC 4 folder](https://github.com/sumanthcloudm-sudo/demo-app/tree/main/poc-4) before continuing with MinIO setup.

### Step 11 — Start MinIO

```bash
docker compose up -d
```

### Step 12 — Confirm the MinIO container is running

```bash
docker ps
```

### Step 13 — Configure the WORM bucket

```bash
chmod +x minio-setup.sh
```

```bash
./minio-setup.sh
```

### Step 14 — Check the bucket and retention

```bash
mc ls local
```

```bash
mc retention info local/accidion-audit-worm
```

Expected configuration:
- Bucket: `accidion-audit-worm`
- Object Lock: enabled
- Default retention: COMPLIANCE, one day

### Step 15 — Display the audit record

```bash
cat secure/audit-record.json
```

### Step 16 — Display the audit hash anchor

```bash
cat secure/audit-hash.json
```

### Step 17 — Calculate the audit record SHA-256 hash

```bash
sha256sum secure/audit-record.json
```

### Step 18 — Run WORM verification

```bash
./secure/verify-worm.sh
```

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

## 4. 10-minute screen-share demonstration

Present the tests in this order, as requested.

| Time | Demonstration | What the manager should see |
|---|---|---|
| 0:00–1:00 | Introduce POC 4 and show the project files | IaC gate, audit files, verification script, and MinIO files |
| 1:00–3:00 | Run Checkov gate | Test A: insecure configuration blocked; Test B: secured configuration passed |
| 3:00–4:00 | Show MinIO container and bucket retention | MinIO running; Object Lock and one-day COMPLIANCE retention configured |
| 4:00–8:00 | Run WORM verification | Deletion denied; original anchor verified; tampering detected |
| 8:00–10:00 | Summarize evidence | B7 Checkov gate and B5 WORM audit anchor demonstrated |

## Completion evidence

- **B7 — IaC security gate:** Checkov rejects the insecure configuration and accepts the secured configuration.
- **B5 — WORM audit anchor:** MinIO Object Lock with COMPLIANCE retention prevents deletion of the retained audit-hash object version; the script verifies the original anchor and detects tampering.

## Safety notes

- Do not commit MinIO credentials or the OpenTofu encryption passphrase.
- Do not run `tofu apply` against AWS for this local POC.
- Do not remove the `minio_data` Docker volume during the demonstration.
- COMPLIANCE-retained object versions cannot be deleted before their retention period expires, including by an administrator.
