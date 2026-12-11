#!/usr/bin/env bash
# ==============================================================================
# Safe State Migration Helper: HCP Terraform -> External Cloud Backend
# Supports Azure Blob, AWS S3, and Google Cloud Storage (GCS) backends.
# Takes a SHA256-checksummed backup before running `terraform init -migrate-state`
# and verifies identical resource counts + a zero-diff plan post-migration.
# ==============================================================================
set -euo pipefail

TF_DIR="${1:?Usage: $0 <terraform_root_dir> <backend_config_hcl>}"
BACKEND_HCL="${2:?Usage: $0 <terraform_root_dir> <backend_config_hcl>}"
BACKUP_DIR="/tmp/tfstate-migration-backup-$(date +%Y%m%d-%H%M%S)"

mkdir -p "${BACKUP_DIR}"
chmod 700 "${BACKUP_DIR}"

echo "[1/5] Backing up current state from HCP Terraform..."
(
  cd "${TF_DIR}"
  terraform state pull > "${BACKUP_DIR}/pre-migration.tfstate"
)
sha256sum "${BACKUP_DIR}/pre-migration.tfstate" > "${BACKUP_DIR}/pre-migration.sha256"
RESOURCE_COUNT=$(jq '.resources | length' "${BACKUP_DIR}/pre-migration.tfstate")
echo "[INFO] Backed up ${RESOURCE_COUNT} resources to ${BACKUP_DIR}/pre-migration.tfstate"

echo ""
echo "[2/5] REMINDER: Before continuing, ensure you have:"
echo "  - Locked the workspace in HCP Terraform to prevent concurrent runs."
echo "  - Replaced the 'cloud {}' block in ${TF_DIR} with 'backend \"azurerm\" {}', 'backend \"s3\" {}', or 'backend \"gcs\" {}'."
read -r -p "Have you updated the backend block and locked the HCP workspace? (yes/no): " CONFIRM
if [ "${CONFIRM}" != "yes" ]; then
  echo "[ABORTED] No changes made. Backup preserved at ${BACKUP_DIR}."
  exit 1
fi

echo "[3/5] Migrating state to external backend using ${BACKEND_HCL}..."
(
  cd "${TF_DIR}"
  terraform init -migrate-state -backend-config="${BACKEND_HCL}"
)

echo "[4/5] Verifying migrated state integrity..."
(
  cd "${TF_DIR}"
  terraform state pull > "${BACKUP_DIR}/post-migration.tfstate"
)
POST_COUNT=$(jq '.resources | length' "${BACKUP_DIR}/post-migration.tfstate")
echo "[INFO] Pre-migration resources: ${RESOURCE_COUNT} | Post-migration resources: ${POST_COUNT}"

if [ "${RESOURCE_COUNT}" -ne "${POST_COUNT}" ]; then
  echo "[ERROR] Resource count mismatch! Investigate immediately before unlocking."
  exit 1
fi

echo "[5/5] Running verification plan (expecting zero infrastructure changes)..."
(
  cd "${TF_DIR}"
  terraform plan -detailed-exitcode
)
echo "[SUCCESS] State migration verified with zero drift. Securely shred ${BACKUP_DIR} after sign-off."
