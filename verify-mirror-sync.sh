#!/usr/bin/env bash
# ==============================================================================
# Provider Mirror Drift Detector
# Compares provider versions in a production `.terraform.lock.hcl` against
# `docker/providers-mirror.tf` so offline mirror mismatches are caught BEFORE
# an incident occurs.
# ==============================================================================
set -euo pipefail

LOCK_FILE="${1:?Usage: $0 <path/to/.terraform.lock.hcl> [path/to/providers-mirror.tf]}"
MIRROR_TF="${2:-docker/providers-mirror.tf}"

if [ ! -f "${LOCK_FILE}" ]; then
  echo "[ERROR] Lock file not found: ${LOCK_FILE}"
  exit 1
fi
if [ ! -f "${MIRROR_TF}" ]; then
  echo "[ERROR] Mirror manifest not found: ${MIRROR_TF}"
  exit 1
fi

echo "[INFO] Checking provider versions in ${LOCK_FILE} against ${MIRROR_TF}..."
DRIFT_FOUND=0

# Parse `provider "<source>" { version = "<ver>" ... }` blocks from .terraform.lock.hcl
CURRENT_PROVIDER=""
while IFS= read -r line; do
  if [[ "${line}" =~ ^provider[[:space:]]+\"([^\"]+)\" ]]; then
    CURRENT_PROVIDER="${BASH_REMATCH[1]}"
  elif [[ -n "${CURRENT_PROVIDER}" && "${line}" =~ ^[[:space:]]*version[[:space:]]*=[[:space:]]*\"([^\"]+)\" ]]; then
    LOCK_VER="${BASH_REMATCH[1]}"
    SHORT_SOURCE="${CURRENT_PROVIDER#registry.terraform.io/}"
    if grep -q "\"${SHORT_SOURCE}\"" "${MIRROR_TF}" || grep -q "\"${CURRENT_PROVIDER}\"" "${MIRROR_TF}"; then
      if grep -A 3 -E "\"(${SHORT_SOURCE}|${CURRENT_PROVIDER})\"" "${MIRROR_TF}" | grep -q "\"${LOCK_VER}\""; then
        echo "  [OK]    ${CURRENT_PROVIDER} == ${LOCK_VER}"
      else
        echo "  [DRIFT] ${CURRENT_PROVIDER} requires ${LOCK_VER} (mismatch in ${MIRROR_TF})"
        DRIFT_FOUND=1
      fi
    else
      echo "  [MISS]  ${CURRENT_PROVIDER} (${LOCK_VER}) is NOT listed in ${MIRROR_TF}"
      DRIFT_FOUND=1
    fi
    CURRENT_PROVIDER=""
  fi
done < "${LOCK_FILE}"

if [ "${DRIFT_FOUND}" -ne 0 ]; then
  echo ""
  echo "[FAIL] Provider mirror drift detected! Update ${MIRROR_TF} and rebuild the DR runner image."
  exit 1
fi

echo ""
echo "[PASS] All locked providers are synchronized with ${MIRROR_TF}."
