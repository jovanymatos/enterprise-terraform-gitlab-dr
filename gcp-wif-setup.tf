# ==============================================================================
# Bootstrap: GCP Remote State (GCS) + GitLab Workload Identity Federation (WIF)
# Creates:
#   1. KMS Keyring & CMEK CryptoKey (90-day automatic rotation)
#   2. Hardened GCS Bucket (Object Versioning, Soft Delete, Uniform Access, PAP)
#   3. Workload Identity Pool & GitLab OIDC Provider restricted to project + main
#   4. Dedicated Service Account with least-privilege GCS & KMS IAM bindings
# Zero static Service Account JSON keys.
# ==============================================================================

variable "gcp_project_id" {
  type        = string
  description = "GCP Project ID hosting the Terraform DR state and WIF pool"
}

variable "gcp_region" {
  type    = string
  default = "us-east1"
}

variable "gitlab_url" {
  type        = string
  description = "Base URL of your GitLab instance (e.g., https://gitlab.com)"
  default     = "https://gitlab.com"
}

variable "gitlab_project_path" {
  type        = string
  description = "Full GitLab group/project path (e.g., cloud-security/infra-prod)"
}

variable "state_bucket_name" {
  type        = string
  description = "Globally unique GCS bucket name for Terraform state"
}

data "google_project" "current" {
  project_id = var.gcp_project_id
}

# 1. CMEK for Terraform State Encryption
resource "google_kms_key_ring" "tfstate" {
  name     = "kr-tfstate-dr"
  location = var.gcp_region
  project  = var.gcp_project_id
}

resource "google_kms_crypto_key" "tfstate" {
  name            = "key-tfstate-dr"
  key_ring        = google_kms_key_ring.tfstate.id
  rotation_period = "7776000s" # 90 days
}

resource "google_kms_crypto_key_iam_member" "gcs_cmek" {
  crypto_key_id = google_kms_crypto_key.tfstate.id
  role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"
  member        = "serviceAccount:service-${data.google_project.current.number}@gs-project-accounts.iam.gserviceaccount.com"
}

# 2. Hardened GCS Bucket for Decoupled Terraform State
resource "google_storage_bucket" "tfstate" {
  name                        = var.state_bucket_name
  project                     = var.gcp_project_id
  location                    = var.gcp_region
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  versioning {
    enabled = true
  }

  soft_delete_policy {
    retention_duration_seconds = 2592000 # 30 days
  }

  encryption {
    default_kms_key_name = google_kms_crypto_key.tfstate.id
  }

  depends_on = [google_kms_crypto_key_iam_member.gcs_cmek]
}

# 3. Workload Identity Pool & GitLab OIDC Provider
resource "google_iam_workload_identity_pool" "gitlab" {
  project                   = var.gcp_project_id
  workload_identity_pool_id = "gitlab-terraform-dr-pool"
  display_name              = "GitLab Terraform DR Pool"
  description               = "OIDC identity pool for GitLab CI/CD Terraform failover runners"
}

resource "google_iam_workload_identity_pool_provider" "gitlab" {
  project                            = var.gcp_project_id
  workload_identity_pool_id          = google_iam_workload_identity_pool.gitlab.workload_identity_pool_id
  workload_identity_pool_provider_id = "gitlab-oidc-provider"
  display_name                       = "GitLab OIDC Provider"

  attribute_mapping = {
    "google.subject"           = "assertion.sub"
    "attribute.project_path"   = "assertion.project_path"
    "attribute.ref"            = "assertion.ref"
    "attribute.ref_protected"  = "assertion.ref_protected"
  }

  # Enforce strict project + protected main branch condition
  attribute_condition = "attribute.project_path == '${var.gitlab_project_path}' && attribute.ref == 'main' && attribute.ref_protected == 'true'"

  oidc {
    issuer_uri        = var.gitlab_url
    allowed_audiences = [var.gitlab_url]
  }
}

# 4. Dedicated Terraform DR Service Account + Impersonation Binding
resource "google_service_account" "gitlab_dr" {
  project      = var.gcp_project_id
  account_id   = "sa-gitlab-terraform-dr"
  display_name = "GitLab Terraform DR Deployer"
}

resource "google_service_account_iam_member" "wif_binding" {
  service_account_id = google_service_account.gitlab_dr.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.gitlab.name}/attribute.project_path/${var.gitlab_project_path}"
}

resource "google_storage_bucket_iam_member" "gitlab_dr_state_rw" {
  bucket = google_storage_bucket.tfstate.name
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.gitlab_dr.email}"
}

output "gcp_wif_audience" {
  value       = "//iam.googleapis.com/${google_iam_workload_identity_pool_provider.gitlab.name}"
  description = "Set as GitLab CI/CD Variable: GCP_WIF_AUDIENCE"
}

output "gcp_service_account_email" {
  value       = google_service_account.gitlab_dr.email
  description = "Set as GitLab CI/CD Variable: GCP_SERVICE_ACCOUNT_EMAIL"
}

output "gcs_state_bucket" {
  value = google_storage_bucket.tfstate.name
}
