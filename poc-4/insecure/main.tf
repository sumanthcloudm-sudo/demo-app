terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

resource "aws_s3_bucket" "audit" {
  bucket = "accidion-poc4-insecure-audit-demo"
  # Intentionally insecure for the Checkov negative test:
  # no server-side encryption, versioning, or public-access block.
}

resource "aws_s3_bucket_acl" "audit" {
  bucket = aws_s3_bucket.audit.id
  acl    = "public-read"
}
