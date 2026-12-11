# ==============================================================================
# Decoupled AWS S3 Remote State Backend (OIDC + S3 Native Lockfiles)
# Requires Terraform >= 1.10 for native S3 lockfiles (no DynamoDB required).
# Usage: terraform init -backend-config="backend-aws-oidc.hcl"
# ==============================================================================
bucket       = "enterprise-tfstate-prod-us-east-1"
key          = "prod/core-infrastructure.tfstate"
region       = "us-east-1"
encrypt      = true
use_lockfile = true
