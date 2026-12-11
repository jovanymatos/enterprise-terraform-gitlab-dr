# ==============================================================================
# Bootstrap: AWS S3 Remote State + GitLab OIDC IAM Role
# Creates:
#   1. Versioned, KMS-encrypted S3 Bucket with Public Access Block
#   2. AWS IAM OIDC Identity Provider for GitLab
#   3. IAM Role restricted by JWT `sub` claim to main branch
# ==============================================================================

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "gitlab_domain" {
  type        = string
  description = "GitLab hostname without scheme (e.g., gitlab.com)"
  default     = "gitlab.com"
}

variable "gitlab_project_path" {
  type        = string
  description = "Full GitLab group/project path (e.g., cloud-security/infra-prod)"
}

variable "state_bucket_name" {
  type        = string
  description = "Globally unique S3 bucket name for Terraform state"
}

resource "aws_kms_key" "tfstate" {
  description             = "KMS key for Terraform remote state encryption"
  deletion_window_in_days = 30
  enable_key_rotation     = true
}

resource "aws_s3_bucket" "tfstate" {
  bucket = var.state_bucket_name
}

resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  rule {
    apply_server_side_encryption_by_default {
      kms_master_key_id = aws_kms_key.tfstate.arn
      sse_algorithm     = "aws:kms"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket                  = aws_s3_bucket.tfstate.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

data "tls_certificate" "gitlab" {
  url = "https://${var.gitlab_domain}"
}

resource "aws_iam_openid_connect_provider" "gitlab" {
  url             = "https://${var.gitlab_domain}"
  client_id_list  = ["https://${var.gitlab_domain}"]
  thumbprint_list = [data.tls_certificate.gitlab.certificates[0].sha1_fingerprint]
}

resource "aws_iam_role" "gitlab_dr" {
  name = "role-gitlab-terraform-dr-prod"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.gitlab.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${var.gitlab_domain}:aud" = "https://${var.gitlab_domain}"
            "${var.gitlab_domain}:sub" = "project_path:${var.gitlab_project_path}:ref_type:branch:ref:main"
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "gitlab_dr_state" {
  name = "tfstate-s3-access"
  role = aws_iam_role.gitlab_dr.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = [aws_s3_bucket.tfstate.arn]
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = ["${aws_s3_bucket.tfstate.arn}/*"]
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Decrypt", "kms:GenerateDataKey", "kms:Encrypt"]
        Resource = [aws_kms_key.tfstate.arn]
      }
    ]
  })
}

output "aws_role_arn" {
  value       = aws_iam_role.gitlab_dr.arn
  description = "Set as GitLab CI/CD Variable: AWS_ROLE_ARN"
}
