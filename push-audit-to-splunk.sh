#!/usr/bin/env bash
# ==============================================================================
# Splunk HTTP Event Collector (HEC) Audit Emitter
# Preserves NIST CSF / Change-Management & Regulatory Audit Evidence when
# HCP Terraform Audit Logs are unavailable.
# Required CI Variables: SPLUNK_HEC_URL, SPLUNK_HEC_TOKEN
# ==============================================================================
set -euo pipefail

EVENT_TYPE="unknown"
STATUS="unknown"
DETAILS=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --event-type) EVENT_TYPE="$2"; shift 2 ;;
    --status)     STATUS="$2"; shift 2 ;;
    --details)    DETAILS="$2"; shift 2 ;;
    *) echo "[ERROR] Unknown argument: $1"; exit 1 ;;
  esac
done

if [ -z "${SPLUNK_HEC_URL:-}" ] || [ -z "${SPLUNK_HEC_TOKEN:-}" ]; then
  echo "[WARN] SPLUNK_HEC_URL or SPLUNK_HEC_TOKEN not configured; skipping Splunk HEC push."
  exit 0
fi

TIMESTAMP=$(date +%s)
PAYLOAD=$(jq -n \
  --arg time "${TIMESTAMP}" \
  --arg host "${CI_SERVER_HOST:-gitlab-dr}" \
  --arg source "gitlab-terraform-dr" \
  --arg sourcetype "terraform:dr:audit" \
  --arg event_type "${EVENT_TYPE}" \
  --arg status "${STATUS}" \
  --arg details "${DETAILS}" \
  --arg project "${CI_PROJECT_PATH:-local}" \
  --arg branch "${CI_COMMIT_REF_NAME:-unknown}" \
  --arg commit "${CI_COMMIT_SHA:-unknown}" \
  --arg actor "${GITLAB_USER_LOGIN:-unknown}" \
  --arg actor_email "${GITLAB_USER_EMAIL:-unknown}" \
  --arg pipeline_id "${CI_PIPELINE_ID:-0}" \
  --arg pipeline_url "${CI_PIPELINE_URL:-none}" \
  --arg job_id "${CI_JOB_ID:-0}" \
  --arg ticket "${DR_CHANGE_TICKET:-UNSPECIFIED}" \
  '{
    time: ($time | tonumber),
    host: $host,
    source: $source,
    sourcetype: $sourcetype,
    event: {
      event_type: $event_type,
      status: $status,
      details: $details,
      project: $project,
      branch: $branch,
      commit_sha: $commit,
      actor: $actor,
      actor_email: $actor_email,
      pipeline_id: $pipeline_id,
      pipeline_url: $pipeline_url,
      job_id: $job_id,
      change_ticket: $ticket
    }
  }')

HTTP_CODE=$(curl -sS -o /tmp/splunk_resp.txt -w "%{http_code}" \
  --retry 3 --retry-delay 2 --max-time 10 \
  -X POST "${SPLUNK_HEC_URL}" \
  -H "Authorization: Splunk ${SPLUNK_HEC_TOKEN}" \
  -H "Content-Type: application/json" \
  -d "${PAYLOAD}")

if [ "${HTTP_CODE}" -ge 200 ] && [ "${HTTP_CODE}" -lt 300 ]; then
  echo "[AUDIT] Splunk HEC event '${EVENT_TYPE}' (${STATUS}) ingested (HTTP ${HTTP_CODE})."
else
  echo "[ERROR] Splunk HEC ingestion failed (HTTP ${HTTP_CODE}): $(cat /tmp/splunk_resp.txt)"
  exit 1
fi
