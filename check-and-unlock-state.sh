#!/usr/bin/env bash
# ==============================================================================
# Multi-Cloud State Lock Inspection & Safe Break-Lease / Unlock Utility
# Prevents split-brain writes by checking Azure Blob leases, AWS S3 `.tflock`,
# or GCP GCS `.tflock` objects before initiating GitLab DR failover.
# ==============================================================================
set -euo pipefail

MODE="${1:?Usage: $0 <azure|aws|gcs> <inspect|unlock> ...}"
ACTION="${2:?Usage: $0 <azure|aws|gcs> <inspect|unlock> ...}"

if [ "${MODE}" = "azure" ]; then
  STORAGE_ACCOUNT="${3:?Missing STORAGE_ACCOUNT}"
  CONTAINER="${4:?Missing CONTAINER}"
  BLOB_NAME="${5:?Missing BLOB_NAME}"

  echo "[INFO] Checking Azure Blob lease state for ${STORAGE_ACCOUNT}/${CONTAINER}/${BLOB_NAME}..."
  az storage blob show \
    --account-name "${STORAGE_ACCOUNT}" \
    --container-name "${CONTAINER}" \
    --name "${BLOB_NAME}" \
    --auth-mode login \
    --query "{leaseState:properties.lease.state, leaseStatus:properties.lease.status, lastModified:properties.lastModified}" \
    -o table

  if [ "${ACTION}" = "unlock" ]; then
    echo "[WARNING] Breaking a state lease while an HCP worker is still active causes STATE CORRUPTION."
    read -r -p "Confirm HCP Terraform worker is terminated (type BREAK-LEASE): " CONFIRM
    if [ "${CONFIRM}" = "BREAK-LEASE" ]; then
      az storage blob lease break \
        --account-name "${STORAGE_ACCOUNT}" \
        --container-name "${CONTAINER}" \
        --blob-name "${BLOB_NAME}" \
        --auth-mode login
      echo "[INFO] Azure Blob lease broken. Proceed with GitLab DR pipeline."
    else
      echo "[ABORTED] Lease was NOT broken."
      exit 1
    fi
  fi

elif [ "${MODE}" = "aws" ]; then
  BUCKET="${3:?Missing S3 BUCKET}"
  STATE_KEY="${4:?Missing STATE_KEY (e.g., prod/core-infrastructure.tfstate)}"
  LOCK_KEY="${STATE_KEY}.tflock"

  echo "[INFO] Checking for S3 native lockfile s3://${BUCKET}/${LOCK_KEY}..."
  if aws s3api head-object --bucket "${BUCKET}" --key "${LOCK_KEY}" >/dev/null 2>&1; then
    echo "[LOCKED] Active S3 lockfile found:"
    aws s3 cp "s3://${BUCKET}/${LOCK_KEY}" - | jq .
    if [ "${ACTION}" = "unlock" ]; then
      read -r -p "Confirm HCP worker is terminated and remove lockfile (type FORCE-UNLOCK): " CONFIRM
      if [ "${CONFIRM}" = "FORCE-UNLOCK" ]; then
        aws s3 rm "s3://${BUCKET}/${LOCK_KEY}"
        echo "[INFO] S3 lockfile removed."
      else
        echo "[ABORTED] Lockfile preserved."
        exit 1
      fi
    fi
  else
    echo "[CLEAR] No active S3 lockfile found. Safe to proceed."
  fi

elif [ "${MODE}" = "gcs" ]; then
  BUCKET="${3:?Missing GCS BUCKET}"
  STATE_PREFIX="${4:?Missing GCS STATE_PREFIX (e.g., terraform/state/prod/core-infrastructure)}"
  LOCK_URI="gs://${BUCKET}/${STATE_PREFIX}/default.tflock"

  echo "[INFO] Checking for GCS state lockfile ${LOCK_URI}..."
  if gcloud storage ls "${LOCK_URI}" >/dev/null 2>&1; then
    echo "[LOCKED] Active GCS lockfile found:"
    gcloud storage cat "${LOCK_URI}" | jq .
    if [ "${ACTION}" = "unlock" ]; then
      read -r -p "Confirm HCP worker is terminated and remove GCS lockfile (type FORCE-UNLOCK): " CONFIRM
      if [ "${CONFIRM}" = "FORCE-UNLOCK" ]; then
        gcloud storage rm "${LOCK_URI}"
        echo "[INFO] GCS lockfile removed."
      else
        echo "[ABORTED] Lockfile preserved."
        exit 1
      fi
    fi
  else
    echo "[CLEAR] No active GCS lockfile found. Safe to proceed."
  fi

else
  echo "[ERROR] Invalid mode: ${MODE}. Use 'azure', 'aws', or 'gcs'."
  exit 1
fi
