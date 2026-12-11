#!/usr/bin/env bash
# ==============================================================================
# GitHub Repository Hygiene Check & Publish Helper
# Usage:
#   ./scripts/publish-to-github.sh <repo-name> [private|public] [github-owner]
# Example:
#   ./scripts/publish-to-github.sh enterprise-terraform-gitlab-dr private jovanymatos
# ==============================================================================
set -euo pipefail

REPO_NAME="${1:?Usage: $0 <repo-name> [private|public] [github-owner]}"
VISIBILITY="${2:-private}"
OWNER="${3:-jovanymatos}"

echo "[1/4] Running pre-commit hygiene check (scanning for state files or static keys)..."
if find . -maxdepth 4 \( -name "*.tfstate" -o -name "*.tfstate.*" -o -name "*credentials*.json" \) | grep -q .; then
  echo "[ERROR] Sensitive state or credential files detected! Remove them before pushing."
  exit 1
fi
echo "[OK] No .tfstate or credential files found in working tree."

echo "[2/4] Initializing Git repository on branch 'main'..."
if [ ! -d ".git" ]; then
  git init -b main
fi
git add .
if ! git diff --cached --quiet; then
  git commit -m "Initial commit: Enterprise Multi-Cloud & Wiz Terraform-to-GitLab DR Kit v2.0"
else
  echo "[INFO] Nothing new to commit; working tree already committed."
fi

echo "[3/4] Publishing to GitHub (${OWNER}/${REPO_NAME}, visibility=${VISIBILITY})..."
if command -v gh >/dev/null 2>&1; then
  if gh repo view "${OWNER}/${REPO_NAME}" >/dev/null 2>&1; then
    echo "[INFO] Repo ${OWNER}/${REPO_NAME} already exists; pushing updates to origin/main..."
    git remote remove origin 2>/dev/null || true
    git remote add origin "https://github.com/${OWNER}/${REPO_NAME}.git"
    git push -u origin main
  else
    gh repo create "${OWNER}/${REPO_NAME}" \
      --"${VISIBILITY}" \
      --description "Enterprise Multi-Cloud (Azure, AWS, GCP) & Wiz Terraform-to-GitLab CI/CD Disaster Recovery Kit" \
      --source=. \
      --remote=origin \
      --push
  fi
  echo "[4/4] Done! View repo at: https://github.com/${OWNER}/${REPO_NAME}"
else
  echo "[WARN] GitHub CLI ('gh') not found in PATH."
  echo "Create the repository manually at https://github.com/new (name: ${REPO_NAME}), then run:"
  echo "  git remote add origin https://github.com/${OWNER}/${REPO_NAME}.git"
  echo "  git push -u origin main"
fi
