# Enterprise Multi-Cloud & Wiz Terraform-to-GitLab Failover (DR) Kit

A complete, GitHub-ready 22-file disaster recovery kit enabling resilient, air-gapped Terraform deployments across **Microsoft Azure**, **Amazon Web Services (AWS)**, **Google Cloud Platform (GCP)**, and **Wiz** via **GitLab CI/CD** in the event **HCP Terraform** or the **HashiCorp Public Registry** is unavailable.

> **Executive Plan PDF:** See [`docs/enterprise-terraform-gitlab-dr-plan.pdf`](docs/enterprise-terraform-gitlab-dr-plan.pdf) for the full architecture, governance matrix, failover/failback runbook, and quarterly DR drill sign-off sheet.

## Key Capabilities
* **Multi-Cloud & Wiz Deployment Parity:** Separates `STATE_BACKEND` (`azure` | `aws` | `gcs`) from `TARGET_PLATFORM` (`azure` | `aws` | `gcp` | `wiz`) so Wiz and cloud workloads deploy cleanly against a single decoupled state file (`RPO = 0`).
* **Zero Static Cloud Keys:** Uses GitLab OIDC for Azure Entra ID (`shared_access_key_enabled = false`), AWS IAM Web Identity, and GCP Workload Identity Federation (WIF).
* **Air-Gapped Provider Mirror:** Hardened non-root Docker runner pre-packages SHA256-verified Terraform `1.10.5`, `wizcli`, `checkov`, and mirrored Azure, AWS, GCP, and Wiz providers.
* **Two-Stage Wiz Security Gates:** Enforces both static HCL scanning (`iac_wiz_static_scan`) and resolved execution plan scanning (`iac_wiz_plan_scan` on `tfplan.json`) plus Checkov before `tf_apply`.
* **Regulatory Audit Parity:** Automatically pushes structured JSON telemetry to **Splunk HEC** (`sourcetype="terraform:dr:audit"`).

## Repository Layout (22 Files)

```text
enterprise-terraform-gitlab-dr/
├── .gitlab-ci.yml                                  # 7-stage multi-cloud/Wiz failover, plan-scan, build & drill pipeline
├── .gitignore                                      # Blocks .tfstate, .terraform/, *.tfvars, plan binaries & credentials
├── README.md                                       # Quick-start overview & GitHub/GitLab deployment guide
├── docker/
│   ├── Dockerfile                                  # Hardened non-root DR runner (Terraform, Wiz CLI, Checkov, mirrored providers)
│   ├── providers-mirror.tf                         # Declarative provider mirror (Azure, AWS, GCP, Wiz, utilities)
│   └── terraformrc                                 # Strict offline filesystem_mirror (registry.terraform.io + tf.app.wiz.io)
├── terraform/
│   ├── backend-azure-oidc.hcl                      # Decoupled Azure Blob backend (OIDC + Entra ID, zero static keys)
│   ├── backend-aws-oidc.hcl                        # Decoupled AWS S3 backend (OIDC + native S3 lockfiles)
│   ├── backend-gcs-wif.hcl                         # Decoupled GCP GCS backend (WIF OIDC + native GCS locking)
│   ├── bootstrap-oidc/
│   │   ├── azure-oidc-setup.tf                     # Azure state storage + GitLab OIDC Federated Credential
│   │   ├── aws-oidc-setup.tf                       # AWS KMS S3 state bucket + GitLab OIDC IAM Role
│   │   └── gcp-wif-setup.tf                        # GCP CMEK GCS bucket + Workload Identity Pool & Provider
│   └── examples/
│       ├── gcp-iac-starter/main.tf                 # Ready-to-use GCP Terraform root module template
│       └── wiz-iac-starter/main.tf                 # Ready-to-use Wiz Terraform root module template
├── scripts/
│   ├── migrate-state-from-hcp.sh                   # Guarded HCP -> Azure/AWS/GCS state migration with SHA256 backup
│   ├── check-and-unlock-state.sh                   # Azure Blob lease / AWS S3 / GCP GCS `.tflock` inspector & safe unlock
│   ├── push-audit-to-splunk.sh                     # Retry-safe Splunk HEC audit event emitter
│   ├── verify-mirror-sync.sh                       # Detects provider version drift between .terraform.lock.hcl and mirror
│   └── publish-to-github.sh                        # Pre-commit hygiene check & one-command GitHub CLI publish helper
└── docs/
    ├── enterprise-terraform-gitlab-dr-plan.pdf     # Executive Disaster Recovery & Failover Plan (PDF)
    ├── ENTERPRISE-DR-PLAN.md                       # Full architecture & governance failover plan (Markdown)
    └── DR-RUNBOOK.md                               # Executable Failover, Failback, Splunk SPL & Quarterly Drill SOP
```

## Quick-Start Deployment Order

1. **Bootstrap Decoupled State & OIDC/WIF:** Apply `azure-oidc-setup.tf`, `aws-oidc-setup.tf`, and/or `gcp-wif-setup.tf` and record the OIDC outputs.
2. **Migrate State Out of HCP Terraform:** Lock your HCP workspace, update your `backend` block, and run `./scripts/migrate-state-from-hcp.sh <tf_dir> <backend_hcl>`.
3. **Sync Provider Mirrors:** Run `./scripts/verify-mirror-sync.sh <path/to/.terraform.lock.hcl>` and align `docker/providers-mirror.tf` with your exact locked versions.
4. **Configure GitLab CI/CD Variables & Protections:** Populate the masked/protected variables listed in `docs/DR-RUNBOOK.md`, protect `main`, and enforce peer approval on `production-dr`.
5. **Build the Air-Gapped Runner & Run a Baseline Drill:** Trigger `build_dr_runner_image` (schedule monthly on `0 2 1 * *`), then execute `dr_drill_offline_check` in non-prod.

## Publishing to GitHub

```bash
# Option A: Automated helper (uses GitHub CLI `gh`)
./scripts/publish-to-github.sh enterprise-terraform-gitlab-dr private

# Option B: Standard Git push
git init -b main
git add .
git commit -m "Initial commit: Enterprise Multi-Cloud & Wiz Terraform-to-GitLab DR Kit v2.0"
git remote add origin https://github.com/<your-org-or-user>/enterprise-terraform-gitlab-dr.git
git push -u origin main
```
