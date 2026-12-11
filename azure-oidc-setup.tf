# ==============================================================================
# Bootstrap: Azure Remote State + GitLab OIDC Federated Identity Credential
# Creates:
#   1. Hardened GRS Azure Storage Account (versioning, 30d soft-delete, shared keys OFF)
#   2. Entra ID App Registration & Service Principal for GitLab DR Pipeline
#   3. Federated Credential scoped strictly to main branch
#   4. Least-privilege RBAC (Storage Blob Data Contributor on tfstate container)
# ==============================================================================

variable "location" {
  type    = string
  default = "eastus2"
}

variable "gitlab_url" {
  type        = string
  description = "Base URL of your GitLab instance (e.g., https://gitlab.com or https://gitlab.internal.company.com)"
  default     = "https://gitlab.com"
}

variable "gitlab_project_path" {
  type        = string
  description = "Full GitLab group/project path (e.g., cloud-security/infra-prod)"
}

variable "storage_account_name" {
  type        = string
  description = "Globally unique lowercase alphanumeric name (3-24 chars)"
}

resource "azurerm_resource_group" "tfstate" {
  name     = "rg-tfstate-prod-001"
  location = var.location
}

resource "azurerm_storage_account" "tfstate" {
  name                            = var.storage_account_name
  resource_group_name             = azurerm_resource_group.tfstate.name
  location                        = azurerm_resource_group.tfstate.location
  account_tier                    = "Standard"
  account_replication_type        = "GRS"
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false

  # Disables static storage keys entirely (satisfies Wiz SECRET-SYSTEM-8 / Zero Trust)
  shared_access_key_enabled       = false
  default_to_oauth_authentication = true

  blob_properties {
    versioning_enabled = true
    delete_retention_policy {
      days = 30
    }
    container_delete_retention_policy {
      days = 30
    }
  }
}

resource "azurerm_storage_container" "tfstate" {
  name                  = "tfstate"
  storage_account_id    = azurerm_storage_account.tfstate.id
  container_access_type = "private"
}

resource "azuread_application" "gitlab_dr" {
  display_name = "sp-gitlab-terraform-dr-prod"
}

resource "azuread_service_principal" "gitlab_dr" {
  client_id = azuread_application.gitlab_dr.client_id
}

resource "azuread_application_federated_identity_credential" "gitlab_prod_dr" {
  application_id = azuread_application.gitlab_dr.id
  display_name   = "gitlab-main-production-dr"
  description    = "Allows GitLab CI/CD on main branch to authenticate via OIDC"
  audiences      = [var.gitlab_url]
  issuer         = var.gitlab_url
  subject        = "project_path:${var.gitlab_project_path}:ref_type:branch:ref:main"
}

resource "azurerm_role_assignment" "gitlab_dr_state_rw" {
  scope                = azurerm_storage_container.tfstate.resource_manager_id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azuread_service_principal.gitlab_dr.object_id
}

output "arm_client_id" {
  value       = azuread_application.gitlab_dr.client_id
  description = "Set as GitLab CI/CD Variable: ARM_CLIENT_ID"
}

output "storage_account_id" {
  value = azurerm_storage_account.tfstate.id
}
