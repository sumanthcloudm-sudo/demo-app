# POC 4 — IaC Security, Local State Encryption, and WORM Audit Protection

## 1. POC objective

This POC demonstrates four task stages on a developer laptop:

1. **IaC security gate:** use Checkov to reject an intentionally insecure S3-style Terraform configuration and accept the secured configuration.
2. **OpenTofu local state encryption:** configure encryption for local state and saved plan files. The S3 configurations are static examples for scanning only; they are not deployed.
3. **WORM audit storage:** run MinIO locally in Docker, create an Object-Locked bucket, and configure one-day COMPLIANCE retention.
4. **Audit verification and demo:** upload a SHA-256 audit hash anchor, prove that the retained object version cannot be deleted, retrieve the original anchor, and detect a tampered audit-record copy.

**No AWS account, cloud deployment, paid service, production database, remote S3 backend, or multi-region setup is required. Do not run \`tofu apply\` against AWS.**

## 2. POC 4 folder structure

Run commands from the \`poc-4\` directory.

\`\`\`text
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
\`\`\`

## 3. Software requirements and version baseline

Use a 64-bit Ubuntu Linux environment. Ubuntu 24.04 LTS is the recommended baseline. Windows users can use Ubuntu 24.04 on WSL2 with Docker Desktop's WSL2 integration enabled.

| Software | Version requirement for this POC | Used for |
|---|---|---|
| Ubuntu | 24.04 LTS (64-bit) | Local environment |
| Git | 2.40 or newer | Clone repository |
| Bash | 5.x | Run scripts |
| Python | 3.10 or newer | Checkov installation |
| OpenTofu | 1.8 or newer | IaC and state/plan encryption |
| Checkov | Current stable release | IaC security scanning |
| Docker Engine | 27 or newer | Run MinIO |
| Docker Compose | V2 plugin | Start MinIO |
| MinIO Server | Image declared in \`docker-compose.yml\` | Local S3-compatible storage |
| MinIO Client (\`mc\`) | Current stable release | Create bucket and set retention |
| AWS CLI | Version 2 | S3-compatible requests to MinIO |
| jq | 1.6 or newer | Read JSON |
| GNU Coreutils | Provides \`sha256sum\` | SHA-256 calculation |

The MinIO server image is currently declared as \`quay.io/minio/minio:latest\` in the Compose file. Therefore, the server image is not pinned to a fixed release; use the image declared in the repository for this POC.

Official installation documentation:

- Ubuntu: https://ubuntu.com/download/desktop
- Git: https://git-scm.com/downloads
- OpenTofu: https://opentofu.org/docs/intro/install/
- Checkov: https://www.checkov.io/2.Basics/Installing%20Checkov.html
- Docker Engine on Ubuntu: https://docs.docker.com/engine/install/ubuntu/
- Docker Compose: https://docs.docker.com/compose/install/
- MinIO Client: https://min.io/docs/minio/linux/reference/minio-mc.html
- AWS CLI v2: https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html
- jq: https://jqlang.org/download/

## 4. Fresh laptop installation — Windows, Ubuntu, or Linux

Choose **one** setup path below. Do not follow both Docker installation paths.

- **Windows 10/11:** use Ubuntu through WSL2, and run the POC commands inside the Ubuntu terminal. Use Docker Desktop on Windows.
- **Ubuntu 24.04 / Debian-based Linux:** run the Linux commands directly in your Linux terminal and install Docker Engine on Linux.

All POC shell commands are Bash commands. Do not paste them into Windows Command Prompt (CMD) or PowerShell unless the step specifically says PowerShell.

### 4.1 Windows 10/11 — prepare Ubuntu with WSL2

**Step 1: Open PowerShell as Administrator.**

Right-click Start, select **Terminal (Admin)** or **Windows PowerShell (Admin)**, then run:

```powershell
wsl --install -d Ubuntu-24.04
```

Restart Windows if it asks you to. Open **Ubuntu 24.04** from the Start menu. On the first launch, create a Linux username and password. This Linux password is separate from your Windows password.

**Step 2: Update Ubuntu.**

Run these commands in the **Ubuntu terminal**, not in PowerShell:

```bash
sudo apt update
sudo apt upgrade -y
```

**Step 3: Install Docker Desktop for Windows.**

Download and install Docker Desktop:
https://docs.docker.com/desktop/setup/install/windows-install/

During setup, use the WSL2 backend. Open Docker Desktop, go to **Settings → Resources → WSL Integration**, enable integration for **Ubuntu-24.04**, and select **Apply & Restart**.

**Important:** When using Docker Desktop with WSL2, do not install a second Docker Engine inside Ubuntu. Docker Desktop provides the Docker engine to the Ubuntu terminal.

**Step 4: Verify WSL and Docker.**

Open the Ubuntu terminal and run:

```bash
docker --version
docker compose version
docker info
```

If Docker commands are not found, make sure Docker Desktop is running and Ubuntu integration is enabled.

Continue with sections 4.3–4.6 below **inside the Ubuntu terminal**.

### 4.2 Ubuntu 24.04 / Linux — prepare the machine

Use this path if you are running Ubuntu directly, or another supported Debian-based Linux distribution.

**Step 1: Update packages and install basic tools.**

```bash
sudo apt update
sudo apt upgrade -y
sudo apt install -y git curl wget ca-certificates gnupg lsb-release \
  python3 python3-pip python3-venv jq unzip coreutils
```

**Step 2: Check the installed tools.**

```bash
git --version
python3 --version
python3 -m pip --version
jq --version
sha256sum --version
```

**Step 3: Install Docker Engine and Docker Compose.**

Open the official Docker Ubuntu installation guide:
https://docs.docker.com/engine/install/ubuntu/

Follow the section **Install using the apt repository**. Install the packages listed there, including Docker Engine, Docker CLI, containerd, Buildx, and the Docker Compose plugin.

After installation, start Docker:

```bash
sudo systemctl enable --now docker
```

Allow your Linux user to run Docker commands:

```bash
sudo usermod -aG docker "$USER"
```

Log out and log in again so the new group membership takes effect. Then verify:

```bash
docker --version
docker compose version
docker info
```

If you are using WSL2 with Docker Desktop, use section 4.1 instead of installing Docker Engine inside Ubuntu.

### 4.3 Install OpenTofu (Windows WSL2 Ubuntu or Linux)

Install OpenTofu **inside the Ubuntu/Linux environment** where you will run the POC. Follow the official installation guide:
https://opentofu.org/docs/intro/install/

Choose the Linux installation instructions for your CPU architecture and distribution. Install OpenTofu 1.8 or newer.

Verify:

```bash
tofu version
```

You should see an OpenTofu version of 1.8 or newer.

### 4.4 Install Checkov (Windows WSL2 Ubuntu or Linux)

Checkov is installed with Python in a separate virtual environment. Run each command separately in Ubuntu/Linux:

**Step 1: Create the environment.**

```bash
python3 -m venv ~/poc4-checkov
```

**Step 2: Activate it.**

```bash
source ~/poc4-checkov/bin/activate
```

Your terminal prompt may now show `(poc4-checkov)`.

**Step 3: Install Checkov.**

```bash
python -m pip install --upgrade pip
python -m pip install checkov
```

**Step 4: Check the version.**

```bash
checkov --version
```

Whenever you open a new Ubuntu/Linux terminal, activate the environment before using Checkov:

```bash
source ~/poc4-checkov/bin/activate
```

### 4.5 Install MinIO Client (`mc`) (Windows WSL2 Ubuntu or Linux)

MinIO Client is a command-line tool used to create the local MinIO bucket and configure its retention. Install it **inside Ubuntu/Linux**.

For a 64-bit Intel/AMD Linux machine (AMD64):

**Step 1: Download the client.**

```bash
curl -fsSLO https://dl.min.io/client/mc/release/linux-amd64/mc
```

**Step 2: Install it.**

```bash
sudo install -m 755 mc /usr/local/bin/mc
rm -f mc
```

**Step 3: Verify.**

```bash
mc --version
```

If your Linux machine uses ARM64, use the matching ARM64 download from the official MinIO Client documentation:
https://min.io/docs/minio/linux/reference/minio-mc.html

### 4.6 Install AWS CLI version 2 (Windows WSL2 Ubuntu or Linux)

The AWS CLI is used as an S3-compatible command-line client to communicate with **your local MinIO server**. It is not used to connect to or create AWS cloud resources. No AWS account or real AWS credentials are needed.

Install AWS CLI v2 **inside Ubuntu/Linux**.

For a 64-bit Intel/AMD Linux machine (AMD64):

**Step 1: Download the installer.**

```bash
curl -fsSLO https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip
```

**Step 2: Unzip the installer.**

```bash
unzip -q awscli-exe-linux-x86_64.zip
```

**Step 3: Install AWS CLI.**

```bash
sudo ./aws/install
```

**Step 4: Remove the installer files.**

```bash
rm -rf aws awscli-exe-linux-x86_64.zip
```

**Step 5: Verify the version.**

```bash
aws --version
```

For ARM64 or other supported Linux architectures, use the matching package from the official AWS CLI installation guide:
https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html

### 4.7 Final installation check

Open the Ubuntu/Linux terminal and run these commands. If every command prints a version or Docker information without an error, the main tools are ready:

```bash
git --version
python3 --version
tofu version
checkov --version
docker --version
docker compose version
mc --version
aws --version
jq --version
sha256sum --version
```

**Before continuing:** Windows users should now be in the Ubuntu WSL2 terminal with Docker Desktop running. Linux users should be in their normal Linux terminal with Docker Engine running. Continue to Step 5 to get the POC files.

## 5. Get the POC files

If the repository has not already been cloned:

\`\`\`bash
git clone https://github.com/sumanthcloudm-sudo/demo-app.git
cd demo-app/poc-4
\`\`\`

If it is already cloned, change to the existing repository's POC directory:

\`\`\`bash
cd demo-app/poc-4
\`\`\`

Make sure the scripts are executable (this is safe to repeat):

\`\`\`bash
chmod +x gate.sh security-scan.sh minio-setup.sh secure/verify-worm.sh
\`\`\`

---

## 6. Step 1 — IaC security gate with Checkov

### Purpose

Checkov scans two local Terraform/OpenTofu configuration directories:

- \`insecure/\`: intentionally insecure S3-style example; the scan should report security findings and the gate should reject it.
- \`tofu/\`: secured S3-style example; it includes versioning, server-side encryption, and public-access blocking; the scan should pass.

These are static configuration examples for security scanning. They do not create an AWS bucket.

### Run the gate

From \`poc-4\`:

\`\`\`bash
source ~/poc4-checkov/bin/activate
./gate.sh
\`\`\`

The gate runs both tests.

**Expected Test A — insecure configuration**

- Checkov reports one or more security failures.
- The gate reports that the intentionally insecure configuration was blocked.

**Expected Test B — secured configuration**

- Checkov reports no failed checks for the secured configuration.
- The gate reports that the secured configuration passed.

Expected summary:

\`\`\`text
PASS: Checkov blocked the intentionally insecure configuration.
PASS: secured configuration passed Checkov.
\`\`\`

If the insecure scan fails because of a parser, provider, or execution error rather than a security finding, do not count that as a successful negative test. Resolve the scan error and run the gate again.

---

## 7. Step 2 — OpenTofu local state and plan encryption

### Purpose

The \`tofu/encryption.tf\` file configures OpenTofu encryption for local state and plan files. The encryption passphrase is a local secret and must not be stored in Git.

From the POC root:

\`\`\`bash
cd tofu
\`\`\`

Set the local passphrase in the current terminal:

\`\`\`bash
export TOFU_STATE_PASSPHRASE='replace-with-a-long-unique-local-passphrase'
\`\`\`

Use a unique passphrase and do not share it in chat, screenshots, or the shared repository.

Check formatting and initialize:

\`\`\`bash
tofu fmt -check
tofu init
\`\`\`

Validate:

\`\`\`bash
tofu validate
\`\`\`

Return to the POC root:

\`\`\`bash
cd ..
\`\`\`

**Important:** The passphrase must remain available whenever OpenTofu needs to read or write encrypted state or plan files. Keep a secure backup. Losing the passphrase can make encrypted state or plans unrecoverable. The repository's encryption configuration must successfully initialize with the installed OpenTofu version before claiming this step is validated.

**Do not run \`tofu apply\`.** The AWS provider resources are static examples for Checkov; deploying them to AWS is outside this local-only POC.

---

## 8. Step 3 — Start MinIO and configure WORM retention

### Purpose

Run MinIO locally in Docker with a persistent named volume. Create the \`accidion-audit-worm\` bucket with Object Lock and a default one-day COMPLIANCE retention period.

### 8.1 Set local MinIO credentials

From the \`poc-4\` directory:

\`\`\`bash
export MINIO_ROOT_USER='poc4admin'
export MINIO_ROOT_PASSWORD='replace-with-a-strong-local-demo-password'
\`\`\`

Use a strong local password. Do not commit it to Git.

These variables must be set in the terminal used to start Compose. Keep them available in the terminal used for the setup script.

### 8.2 Start MinIO

\`\`\`bash
docker compose up -d
docker ps
\`\`\`

The Compose file names the container \`poc4-minio\` and persists its data in the \`minio_data\` Docker volume.

Check logs if needed:

\`\`\`bash
docker logs poc4-minio
\`\`\`

### 8.3 Open the MinIO Console

- MinIO API: http://localhost:9000
- MinIO Console: http://localhost:9001

Sign in with the local credentials exported above.

### 8.4 Create and configure the WORM bucket

Make sure \`mc\` is installed and the MinIO container is running. Then run:

\`\`\`bash
./minio-setup.sh
\`\`\`

The setup script:

1. Configures the \`local\` MinIO alias.
2. Creates \`accidion-audit-worm\` with Object Lock enabled.
3. Sets default COMPLIANCE retention to one day.
4. Displays the bucket's retention configuration.

Check the bucket:

\`\`\`bash
mc ls local
mc retention info local/accidion-audit-worm
\`\`\`

Expected configuration:

- Bucket: \`accidion-audit-worm\`
- Object Lock: enabled
- Default retention mode: COMPLIANCE
- Default retention period: one day

**WORM/versioning behavior:** Object Lock protects a retained object version. Uploading another object with the same key in a versioned bucket creates a newer version; it does not edit the bytes of the previously retained version. The original retained version must remain protected during its retention period.

---

## 9. Step 4 — Upload audit hash and verify WORM protection

### Purpose

Verify the audit record using SHA-256, upload its hash anchor to MinIO, attempt deletion of the exact retained version, retrieve the original anchor, and detect a modified copy of the audit record.

### 9.1 Check the audit files

The files are:

- \`secure/audit-record.json\`: sample audit record.
- \`secure/audit-hash.json\`: JSON hash anchor for that record.
- \`secure/verify-worm.sh\`: verification script.

### 9.2 Generate/update the SHA-256 hash anchor

From the \`poc-4\` directory:

\`\`\`bash
HASH="$(sha256sum secure/audit-record.json | awk '{print $1}')"

jq --arg hash "$HASH" '.hash = $hash' \
  secure/audit-hash.json > secure/audit-hash.tmp.json

mv secure/audit-hash.tmp.json secure/audit-hash.json
\`\`\`

Inspect the JSON:

\`\`\`bash
jq . secure/audit-hash.json
sha256sum secure/audit-record.json
\`\`\`

The \`.hash\` field must contain the SHA-256 value calculated from the current \`audit-record.json\`. If the audit record is changed later, regenerate the hash anchor before running the verification.

### 9.3 Run the WORM verification script

Confirm that:

- Docker is running.
- The \`poc4-minio\` container is running.
- The \`accidion-audit-worm\` bucket exists.
- One-day COMPLIANCE retention is configured.
- AWS CLI v2 and \`jq\` are installed.

Run:

\`\`\`bash
./secure/verify-worm.sh
\`\`\`

The script performs these checks:

1. Compares the local audit record with the local hash anchor.
2. Uploads \`audit-hash.json\` to the WORM bucket.
3. Attempts to delete the exact uploaded object version.
4. Retrieves the exact retained version.
5. Compares the retrieved anchor with the uploaded anchor.
6. Verifies the original audit record against the hash retrieved from MinIO.
7. Modifies a temporary copy of the audit record and checks that the changed hash does not match the stored anchor.

Expected successful messages include:

\`\`\`text
PASS: Original audit record hash verified
PASS: WORM blocked deletion
PASS: Original WORM anchor unchanged
PASS: Original record verified against MinIO anchor
PASS: Tampering detected against MinIO anchor
=== ALL WORM VERIFICATION TESTS PASSED ===
\`\`\`

The script uses a temporary copy for its tampering test; it does not modify the original audit record.

---

## 10. End-to-end 10-minute demo

| Time | What to show | Expected result |
|---|---|---|
| 0–1 min | Explain POC objective and local architecture | IaC security plus WORM audit protection |
| 1–3 min | Activate Checkov environment and run \`./gate.sh\` | Insecure configuration rejected; secured configuration passes |
| 3–4 min | Show \`tofu/encryption.tf\` and run OpenTofu validation | Local state/plan encryption configuration is validated |
| 4–6 min | Show Docker container, MinIO Console, bucket and retention | MinIO running; Object Lock and one-day COMPLIANCE retention |
| 6–9 min | Run \`./secure/verify-worm.sh\` | Deletion blocked; original anchor retrieved; tampering detected |
| 9–10 min | Review completion criteria | All demonstrated checks pass |

## 11. Definition of Done

| Task requirement | Acceptance evidence |
|---|---|
| Insecure IaC test | Checkov identifies security failures and the gate rejects the configuration |
| Secure IaC test | Checkov passes the secured configuration |
| OpenTofu local encryption | Encryption configuration initializes and validates with the installed OpenTofu version |
| Local MinIO service | MinIO container runs through Docker Compose |
| Persistent storage | Compose uses the \`minio_data\` named volume |
| WORM bucket | \`accidion-audit-worm\` exists with Object Lock enabled |
| Retention | Default COMPLIANCE retention is one day |
| Audit hash | SHA-256 anchor is uploaded to MinIO |
| Deletion protection | Attempt to delete the retained version is denied |
| Integrity verification | Retrieved anchor matches the uploaded anchor and original audit record |
| Tamper detection | Modified temporary record copy does not match the stored hash |

## 12. Troubleshooting

### Docker permission denied

After adding your user to the Docker group, log out and back in (or restart the WSL session):

\`\`\`bash
sudo usermod -aG docker "$USER"
docker ps
\`\`\`

### MinIO container is not running

\`\`\`bash
docker ps -a
docker logs poc4-minio
docker compose up -d
\`\`\`

### MinIO Client cannot connect

Check that MinIO is running and that the local credentials are set in the current terminal:

\`\`\`bash
docker ps
curl -I http://127.0.0.1:9000
mc alias list
\`\`\`

If required, export \`MINIO_ROOT_USER\` and \`MINIO_ROOT_PASSWORD\` again, then rerun:

\`\`\`bash
./minio-setup.sh
\`\`\`

### Checkov is not found

\`\`\`bash
source ~/poc4-checkov/bin/activate
checkov --version
\`\`\`

### Audit hash mismatch

Regenerate the hash using the commands in Step 4. Ensure the audit record has not changed since the hash was generated.

### WORM deletion test does not show a retention denial

Check bucket retention and MinIO logs:

\`\`\`bash
mc retention info local/accidion-audit-worm
docker logs poc4-minio
\`\`\`

Confirm that the bucket was created with Object Lock and that the uploaded object version has active retention. Do not treat unrelated connection, authentication, or CLI errors as proof that WORM blocked deletion.

---

## 13. Security and cleanup notes

- Never commit MinIO credentials or the OpenTofu encryption passphrase.
- Never commit local state files, saved plan files, or local provider/cache directories.
- Keep the encryption passphrase safe and backed up.
- Do not run \`tofu apply\` against AWS for this POC.
- Do not remove the \`minio_data\` Docker volume during the demonstration; it contains the local MinIO data.
- Do not attempt to delete or recreate the WORM bucket while retained objects are still protected.
- COMPLIANCE retention is intentionally restrictive: retained object versions cannot be deleted before the retention period expires, including by an administrator.

To stop the MinIO container after the demo while preserving its data:

\`\`\`bash
docker compose stop
\`\`\`

To start it again later:

\`\`\`bash
docker compose start
\`\`\`

**POC 4 is complete when the Step 1 security gate, Step 2 OpenTofu encryption validation, Step 3 MinIO WORM setup, and Step 4 audit-hash verification all meet the Definition of Done above.**
