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

## 4. Fresh laptop installation — Ubuntu 24.04 only

Follow these steps in order on a fresh **Ubuntu 24.04 LTS, 64-bit** laptop. Run every command in the Ubuntu Terminal. Do not run these commands in Windows PowerShell or Command Prompt.

### 4.1 Update Ubuntu

**Step 1:** Open Terminal.

**Step 2:** Update the package list:

```bash
sudo apt update
```

**Step 3:** Install available updates:

```bash
sudo apt upgrade -y
```

### 4.2 Install basic tools and check their versions

Install the tools one at a time in **Ubuntu 24.04 Terminal**. These commands install software inside Ubuntu; do not run them in Windows PowerShell.

**Step 1: Install Git**

~~~bash
sudo apt install -y git
~~~

Check the version:

~~~bash
git --version
~~~

Ubuntu 24.04 normally provides Git 2.43.x. Git 2.40 or newer is suitable for this POC.

**Step 2: Install Python 3, pip, and the virtual-environment tool**

~~~bash
sudo apt install -y python3 python3-pip python3-venv
~~~

Check Python:

~~~bash
python3 --version
~~~

Ubuntu 24.04 provides Python 3.12.x. Python 3.10 or newer is suitable for this POC.

Check pip:

~~~bash
python3 -m pip --version
~~~

The exact pip version depends on Ubuntu package updates. Confirm that the command prints a pip version and its Python installation path.

**Step 3: Install jq**

~~~bash
sudo apt install -y jq
~~~

Check the version:

~~~bash
jq --version
~~~

Ubuntu 24.04 normally provides jq 1.7.x. jq 1.6 or newer is suitable for this POC.

**Step 4: Install SHA-256 utility**

~~~bash
sudo apt install -y coreutils
~~~

Check the version:

~~~bash
sha256sum --version
~~~

`sha256sum` is included in GNU Coreutils. Ubuntu 24.04 normally provides Coreutils 9.4.x.

**Step 5: Install download, certificate, and archive utilities**

~~~bash
sudo apt install -y curl wget ca-certificates gnupg lsb-release unzip
~~~

These utilities are needed by later installation steps to download software, verify secure connections, configure package repositories, and extract installer files.

**Step 6: Confirm the basic tools**

Run each command separately:

~~~bash
git --version
~~~

~~~bash
python3 --version
~~~

~~~bash
python3 -m pip --version
~~~

~~~bash
jq --version
~~~

~~~bash
sha256sum --version
~~~

The exact patch versions may change as Ubuntu publishes updates. The important minimums for this POC are Git 2.40+, Python 3.10+, jq 1.6+, and a working GNU `sha256sum` command. Continue to Section 4.3 after all checks succeed.
### 4.3 Install Docker Engine and Docker Compose

Install Docker on Ubuntu 24.04 by following the official guide:

https://docs.docker.com/engine/install/ubuntu/

**Step 1: Install Docker Engine and its required packages.**

Follow the official guide's **Install using the apt repository** instructions, then run:

~~~bash
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
~~~

**Step 2: Start Docker.**

~~~bash
sudo systemctl enable --now docker
~~~

**Step 3: Allow your Ubuntu user to run Docker commands.**

~~~bash
sudo usermod -aG docker "$USER"
~~~

Log out and log back in for the group change to take effect.

**Step 4: Check the Docker Engine version.**

~~~bash
docker --version
~~~

**Step 5: Check the Docker Compose version.**

~~~bash
docker compose version
~~~
### 4.4 Install OpenTofu

Install OpenTofu inside Ubuntu 24.04. The commands below add the official OpenTofu package repository and install the `tofu` command.

**Step 1: Install the packages needed to add the repository.**

~~~bash
sudo apt update
sudo apt install -y ca-certificates curl gnupg
~~~

**Step 2: Create the folder for package signing keys.**

~~~bash
sudo install -m 0755 -d /etc/apt/keyrings
~~~

**Step 3: Download the official OpenTofu signing keys.**

~~~bash
curl -fsSL https://get.opentofu.org/opentofu.gpg | sudo tee /etc/apt/keyrings/opentofu.gpg >/dev/null
~~~

~~~bash
curl -fsSL https://packages.opentofu.org/opentofu/tofu/gpgkey | sudo gpg --no-tty --batch --dearmor -o /etc/apt/keyrings/opentofu-repo.gpg
~~~

**Step 4: Allow APT to read the signing keys.**

~~~bash
sudo chmod a+r /etc/apt/keyrings/opentofu.gpg /etc/apt/keyrings/opentofu-repo.gpg
~~~

**Step 5: Add the official OpenTofu package repository.**

~~~bash
echo "deb [signed-by=/etc/apt/keyrings/opentofu.gpg,/etc/apt/keyrings/opentofu-repo.gpg] https://packages.opentofu.org/opentofu/tofu/any/ any main" | sudo tee /etc/apt/sources.list.d/opentofu.list >/dev/null
~~~

~~~bash
sudo chmod a+r /etc/apt/sources.list.d/opentofu.list
~~~

**Step 6: Update the package list.**

~~~bash
sudo apt update
~~~

**Step 7: Install OpenTofu.**

~~~bash
sudo apt install -y tofu
~~~

**Step 8: Check the installed version.**

~~~bash
tofu version
~~~

Required version: **OpenTofu 1.8 or newer**. The command should display the installed OpenTofu version and your Linux platform.

Official installation guide: https://opentofu.org/docs/intro/install/

### 4.5 Install Checkov

**Step 1:** Create a Python virtual environment:

```bash
python3 -m venv ~/poc4-checkov
```

**Step 2:** Activate the environment:

```bash
source ~/poc4-checkov/bin/activate
```

**Step 3:** Update pip:

```bash
python -m pip install --upgrade pip
```

**Step 4:** Install Checkov:

```bash
python -m pip install checkov
```

**Step 5:** Check the Checkov version:

```bash
checkov --version
```

Whenever you open a new Terminal, activate the Checkov environment before running the POC:

```bash
source ~/poc4-checkov/bin/activate
```

### 4.6 Install MinIO Client (`mc`)

These commands are for a 64-bit Intel/AMD Ubuntu laptop.

**Step 1:** Download MinIO Client:

```bash
curl -fsSLO https://dl.min.io/client/mc/release/linux-amd64/mc
```

**Step 2:** Install MinIO Client:

```bash
sudo install -m 755 mc /usr/local/bin/mc
```

**Step 3:** Remove the downloaded installer:

```bash
rm -f mc
```

**Step 4:** Check the version:

```bash
mc --version
```

For an ARM-based Ubuntu machine, use the matching Linux download from the official MinIO Client documentation:

https://min.io/docs/minio/linux/reference/minio-mc.html

### 4.7 Install AWS CLI version 2

AWS CLI is used only to send S3-compatible commands to the **local MinIO server**. You do not need an AWS account or real AWS credentials.

These commands are for a 64-bit Intel/AMD Ubuntu laptop.

**Step 1: Download AWS CLI v2**

```bash
curl -fsSLO https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip
```

**Step 2: Extract the downloaded file**

```bash
unzip -q awscli-exe-linux-x86_64.zip
```

**Step 3: Install AWS CLI v2**

```bash
sudo ./aws/install
```

**Step 4: Remove the downloaded installer files**

```bash
rm -rf aws awscli-exe-linux-x86_64.zip
```

**Step 5: Check the installed version**

```bash
aws --version
```

Expected output format:

```text
aws-cli/2.x.x Python/3.x.x Linux/...
```

For an ARM-based Ubuntu machine, use the matching installer from the official AWS CLI installation guide:

https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html

### 4.8 Confirm all software is installed

Run each command separately in Ubuntu Terminal:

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
docker --version
```

```bash
docker compose version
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

If each command displays its version, the required tools are installed. Keep the Checkov virtual environment active when running Checkov commands.

**Next:** Continue to Section 5, clone the repository (if needed), and enter the `poc-4` folder.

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
