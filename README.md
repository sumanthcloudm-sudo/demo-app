# DevOps POC 1: Container Signing and Automated Deployment Gate

This README follows the implementation steps in the order they are provided. It is written for a developer setting up the POC on a new laptop.

## Repository structure

The main files and folders used by this POC are:

| File or folder | Purpose |
|---|---|
| [`Dockerfile`](Dockerfile) | Defines how Docker builds and runs the sample Java application. |
| [`src/`](src/) | Contains the Java application source code. |
| [`pom.xml`](pom.xml) | Maven project configuration. |
| [`.github/`](.github/) | GitHub Actions workflow configuration, including the image build and signing workflow. |
| [`deploy/`](deploy/) | Kubernetes deployment and service manifests. |
| [`policies/`](policies/) | Kyverno policy definitions used by the POC. |
| [`argocd/`](argocd/) | Argo CD configuration files. |

### Dockerfile

Open the [Dockerfile](Dockerfile) in the repository to view the source file. Its current contents are shown below:

```dockerfile
FROM eclipse-temurin:21-jdk AS build
WORKDIR /app
COPY src/main/java ./src/main/java
RUN mkdir -p classes && javac -d classes src/main/java/com/demo/DemoApp.java

FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=build /app/classes ./classes
EXPOSE 8080
CMD ["java", "-cp", "classes", "com.demo.DemoApp"]
```

**What this Dockerfile does:**

1. Uses Eclipse Temurin Java 21 JDK as the build stage.
2. Copies the Java source code into the build image.
3. Compiles `DemoApp.java` into Java class files.
4. Uses the smaller Eclipse Temurin Java 21 JRE image for the runtime stage.
5. Copies the compiled classes into the runtime image.
6. Exposes application port `8080` and starts `com.demo.DemoApp`.

## Step 1 – Build and push the unsigned Java application image

### What this step does

The Java sample application and its `Dockerfile` are already present in this repository. In this step, you will build the application image on your laptop and push it directly to GitHub Container Registry (GHCR) with the tag `unsigned`.

The image name used by this POC is:

```text
ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

This is the **unsigned image**. It is intentionally pushed directly from the developer's laptop; it is not signed by the GitHub Actions workflow.

### 1.1 Prerequisites

Install these tools before continuing:

| Software | Why it is required | Version check |
|---|---|---|
| Git | Downloads the sample repository and source code. | `git --version` |
| Docker Desktop (Windows/macOS) or Docker Engine (Linux) | Builds the container image and pushes it to GHCR. | `docker --version` |
| Docker Buildx | Provides Docker's image build functionality. It is included with current Docker Desktop installations. | `docker buildx version` |
| GitHub account with access to this repository | Allows you to create a registry token and push the image. | Sign in at [GitHub](https://github.com/) |

**Java and Maven are not required on the laptop for this image-build step.** The repository's Dockerfile uses the Eclipse Temurin Java 21 build image to compile the Java source inside Docker. The Dockerfile and application source are already in the repository.

### 1.2 Install the required software

Choose the instructions for your operating system.

#### Windows 10/11

Open **PowerShell as a normal user** and install Git:

```powershell
winget install --id Git.Git -e
```

Install Docker Desktop:

```powershell
winget install --id Docker.DockerDesktop -e
```

After installation, start Docker Desktop and wait until it reports that Docker is running. If Windows asks you to sign out or restart, do so.

Open a new **Git Bash** terminal for the remaining commands in this README.

#### Ubuntu Linux

Update the package list:

```bash
sudo apt update
```

Install Git and the tools needed to add Docker's official package repository:

```bash
sudo apt install -y git ca-certificates curl
```

Install Docker Engine by following Docker's official Ubuntu instructions:

[Install Docker Engine on Ubuntu](https://docs.docker.com/engine/install/ubuntu/)

After installation, start and enable Docker:

```bash
sudo systemctl enable --now docker
```

If your Linux account is not configured for Docker access, use the approved administrator method for your machine. Do not assume that Docker commands work without `sudo`.

#### macOS

Install Homebrew if it is not already installed:

[Homebrew installation instructions](https://brew.sh/)

Install Git:

```bash
brew install git
```

Install Docker Desktop:

```bash
brew install --cask docker
```

Start Docker Desktop from Applications and wait until Docker reports that it is running.

### 1.3 Verify the installations

Run each command separately in Git Bash, Ubuntu Bash, or macOS Terminal.

Check Git:

```bash
git --version
```

Check Docker CLI:

```bash
docker --version
```

Check Docker Buildx:

```bash
docker buildx version
```

Check that the Docker engine is running and reachable:

```bash
docker info
```

**Expected result:** Each version command displays an installed version. `docker info` displays Docker Engine details without a connection error. If it reports that it cannot connect to the Docker daemon, start Docker Desktop (Windows/macOS) or start Docker Engine (Linux) before continuing.

### 1.4 Clone the repository

If you do not already have the repository on your laptop, clone it:

```bash
git clone https://github.com/sumanthcloudm-sudo/demo-app.git
```

Move into the repository directory:

```bash
cd demo-app
```

If you already cloned the repository, open Git Bash or a terminal in that existing repository folder instead. Do not clone it again.

Confirm that you are in the correct repository:

```bash
git remote -v
```

The output should include `https://github.com/sumanthcloudm-sudo/demo-app.git`.

### 1.5 Build the unsigned image on your laptop

Make sure the terminal is at the repository root (the folder containing the `Dockerfile`).

Build the image and apply the required unsigned tag:

```bash
docker build -t ghcr.io/sumanthcloudm-sudo/demo-app:unsigned .
```

The Dockerfile uses Java 21 build/runtime images and exposes application port `8080`.

Check that the image was created:

```bash
docker image ls ghcr.io/sumanthcloudm-sudo/demo-app
```

**Expected result:** The image list contains the `unsigned` tag.

### 1.6 Push the unsigned image to GHCR

Push the image from your laptop:

```bash
docker push ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

**Expected result:** Docker completes the upload and reports the pushed image reference.

You can check the package in GitHub under the account's **Packages** section. If the package is private, users and automation that need to pull it must have the appropriate package access.

### 1.7 Confirm the image is available in the registry

Check the image reference locally:

```bash
docker image inspect ghcr.io/sumanthcloudm-sudo/demo-app:unsigned
```

The image has now been built and pushed with the `unsigned` tag. Do not treat a successful push as proof that the image is signed. The purpose of the later admission-policy test is to demonstrate that Kubernetes rejects this unsigned image.

**Step 1 complete:** The Java sample application image has been built on the laptop and pushed to GHCR as `ghcr.io/sumanthcloudm-sudo/demo-app:unsigned`.

---

*Further implementation steps will be documented here in the same order as they are provided.*
