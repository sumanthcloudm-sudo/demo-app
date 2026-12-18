# POC 1 – Container Signing and Automated Deployment Gate

## Start here

This repository contains the files for **POC 1**. The files are arranged according to the task requirements. Open them in the order below to understand the application, image build, signing workflow, and Kubernetes security checks.

## 1. Review the project files

1. **[Dockerfile](Dockerfile)** – Instructions used to build the application container image.
2. **[pom.xml](pom.xml)** – Java project configuration and dependencies.
3. **[Application source folder](src/main/java/com/demo/)** – Hello World application source code.

## 2. Review the container build and signing workflow

4. **[GitHub Actions workflow – build-and-sign.yml](.github/workflows/build-and-sign.yml)** – Builds and pushes the container image to GHCR, signs the image with Cosign using GitHub OIDC, verifies the signature, and updates the deployment manifest.

## 3. Review the Kubernetes security policy and deployment files

5. **[Kyverno policy – verify-image.yaml](policies/verify-image.yaml)** – Verifies that an image has a trusted signature and blocks unsigned or untrusted images.
6. **[Deployment manifest – deployment.yaml](deploy/staging/deployment.yaml)** – Kubernetes Deployment manifest; the workflow updates it with the signed image digest.
7. **[Service manifest – service.yaml](deploy/staging/service.yaml)** – Kubernetes Service manifest for the application.

## 4. Run the POC

8. **[POC 1 step-by-step README and exact commands](poc1_readme.md)** – Install prerequisites, build and push the unsigned image, run the GitHub Actions workflow, create the local kind cluster, install Kyverno, apply the policy, and run both tests.

Follow that guide from beginning to end:

- **Test 1:** The unsigned image must be blocked by Kyverno.
- **Test 2:** The image signed by the approved GitHub Actions workflow must be admitted.

## 5. Task deliverables

- GitHub repository containing the Dockerfile, GitHub Actions workflow, and Kyverno policy.
- README with the exact commands used to run the POC.
- 10-minute screen-share demo showing Test 1 failing (unsigned image blocked) and Test 2 passing (signed image admitted).

**Scope:** This repository guide is for POC 1 – Container Signing and Automated Deployment Gate.
