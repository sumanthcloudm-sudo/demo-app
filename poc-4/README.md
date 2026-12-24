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

## 2. Fresh Ubuntu/WSL installation — commands in order

Use Ubuntu 24.04 LTS (64-bit), including Ubuntu on WSL2. Open Ubuntu Terminal and complete Step 1 through Step 4 in order. Run each command separately. Do not skip a step.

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

**1.7 Verify the basic tools**

Run each command separately:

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

**2.1 Create the Docker key directory**

```bash
sudo install -m 0755 -d /etc/apt/keyrings
```

**2.2 Download Docker's official signing key**

```bash
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
```

**2.3 Set the key permissions**

```bash
sudo chmod a+r /etc/apt/keyrings/docker.asc
```

**2.4 Add the Docker APT repository**

```bash
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
```

**2.5 Update the package list**

```bash
sudo apt update
```

**2.6 Install Docker Engine and the Compose plugin**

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

**3.1 Check the OpenTofu version**

```bash
tofu version
```

**3.2 Confirm the command path**

```bash
command -v tofu
```

If `tofu version` reports that the command is missing, follow the official installation guide at https://opentofu.org/docs/intro/install/ and then install:

```bash
sudo apt update
```

```bash
sudo apt install -y tofu
```

### Step 4 — Install Checkov

**4.1 Create a Python virtual environment**

```bash
python3 -m venv ~/poc4-checkov
```

**4.2 Activate the environment**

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

Whenever you open a new terminal, activate the Checkov environment before running the POC:

```bash
source ~/poc4-checkov/bin/activate
```

### Step 5 — Install MinIO Client (mc)

The MinIO Client creates the bucket and configures Object Lock retention.

**5.1 Download the MinIO Client for 64-bit Intel/AMD Linux**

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

**5.4 Remove the downloaded file**

```bash
rm mc
```

**5.5 Verify MinIO Client**

```bash
mc --version
```

For ARM64 Linux, use the matching download from https://min.io/docs/minio/linux/reference/minio-mc.html.

### Step 6 — Install AWS CLI version 2

AWS CLI sends S3-compatible commands to the local MinIO server. An AWS account is not required.

**6.1 Download the 64-bit Intel/AMD installer**

```bash
curl -fsSLO https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip
```

**6.2 Extract the installer**

```bash
unzip -q awscli-exe-linux-x86_64.zip
```

**6.3 Install AWS CLI**

```bash
sudo ./aws/install
```

**6.4 Remove the installer files**

```bash
rm -rf aws awscli-exe-linux-x86_64.zip
```

**6.5 Verify AWS CLI**

```bash
aws --version
```

For ARM64 Linux, use the ARM installer from https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html.

### Final installation check

Run each command separately. Each should display a version:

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

## 3. README — exact commands to run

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
