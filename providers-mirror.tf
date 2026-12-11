# ==============================================================================
# Declarative Multi-Cloud & Wiz Provider Mirror Manifest
# Align versions with your production `.terraform.lock.hcl` files using:
#   ./scripts/verify-mirror-sync.sh <path/to/.terraform.lock.hcl>
# Monthly scheduled GitLab builds will automatically re-mirror these versions.
# ==============================================================================
terraform {
  required_version = ">= 1.10.0"

  required_providers {
    # --- Azure ---
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "4.14.0"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "3.0.2"
    }

    # --- AWS ---
    aws = {
      source  = "hashicorp/aws"
      version = "5.82.2"
    }

    # --- Google Cloud (GCP) ---
    google = {
      source  = "hashicorp/google"
      version = "6.14.1"
    }
    google-beta = {
      source  = "hashicorp/google-beta"
      version = "6.14.1"
    }

    # --- Wiz IaC Provider ---
    # Confirm exact registry source/version against your production .terraform.lock.hcl
    # (Wiz Enterprise Terraform Registry: tf.app.wiz.io/wizsec/wiz)
    wiz = {
      source  = "tf.app.wiz.io/wizsec/wiz"
      version = "1.17.1"
    }

    # --- Common Utility Providers ---
    random = {
      source  = "hashicorp/random"
      version = "3.6.3"
    }
    null = {
      source  = "hashicorp/null"
      version = "3.2.3"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "4.0.6"
    }
  }
}
