# Enterprise Terraform-to-GitLab Disaster Recovery & Failover Plan

## Document Purpose & Scope
This document establishes an enterprise Disaster Recovery (DR) and failover architecture for Infrastructure-as-Code (IaC) delivery in the event **HCP Terraform (Terraform Cloud)** or the **HashiCorp Public Registry** (`registry.terraform.io`) is unavailable. It enables uninterrupted, compliant deployments across **Microsoft Azure**, **Amazon Web Services (AWS)**, **Google Cloud Platform (GCP)**, and **Wiz** using **GitLab CI/CD** as a hardened standby execution plane—without state duplication, static credential sprawl, or bypassed security gates.

---

## 1. Target Failover Architecture

Both the primary orchestrator (HCP Terraform) and the standby execution plane (GitLab CI/CD) target a **single decoupled remote state backend**, guaranteeing **RPO = 0** and eliminating split-brain state corruption.

| Layer | Primary Path (Normal Ops) | Failover Path (DR Mode) | Resilience & Security Control |
| :--- | :--- | :--- | :--- |
| **Execution Engine** | HCP Terraform | GitLab CI/CD Runners | Manual pipeline trigger (`when: manual`); dormant during normal ops |
| **State Backend** | Azure Blob / AWS S3 / GCP GCS | Same Azure Blob / S3 / GCS | Native locking, versioning, 30-day soft-delete, CMEK/KMS encryption |
| **Deployment Targets** | Azure, AWS, GCP, Wiz | Azure, AWS, GCP, Wiz | Unified `STATE_BACKEND` + `TARGET_PLATFORM` pipeline routing |
| **Providers & Modules** | Public & Wiz Registries | GitLab Container Registry | Air-gapped Docker runner image with offline `filesystem_mirror` |
| **Authentication** | HCP Workload Identity / OIDC | GitLab OIDC / GCP WIF / Scoped Wiz SA | Ephemeral tokens; zero static cloud keys (`shared_access_key_enabled = false`) |
| **Security & Policy** | HCP Run Tasks (Wiz) | `wizcli` (Static + Plan) + Checkov | Two-stage blocking scan on both HCL source and `tfplan.json` diffs |
| **Audit & Compliance** | HCP Audit Logs -> Splunk | GitLab CI + HEC Script -> Splunk | Captures actor, commit SHA, change ticket, scan results, and apply status |

---

## 2. Pre-Incident Prerequisites

### 2.1 Decoupled Cloud-Native State Storage
* **Azure:** GRS-replicated Storage Account with Blob Versioning, 30-day soft delete, `shared_access_key_enabled = false` (satisfying Wiz `SECRET-SYSTEM-8`), and Entra ID RBAC (`Storage Blob Data Contributor`).
* **AWS:** KMS-encrypted S3 Bucket with Versioning, Public Access Block, and Terraform 1.10+ native S3 lockfiles (`use_lockfile = true`).
* **Google Cloud (GCP):** CMEK-encrypted GCS Bucket with Object Versioning, 30-day Soft Delete, Uniform Bucket-Level Access, and Enforced Public Access Prevention.
* **Wiz IaC State:** Wiz Terraform deployments store their `.tfstate` in one of the decoupled cloud backends above (Azure Blob, AWS S3, or GCS).

### 2.2 Air-Gapped Provider & Module Mirroring
To eliminate dependency on `registry.terraform.io` and `tf.app.wiz.io` during an outage, the `docker/Dockerfile` pre-mirrors `azurerm`, `azuread`, `aws`, `google`, `google-beta`, `wiz`, `random`, `null`, and `tls` into `/usr/share/terraform/providers` and enforces offline resolution via `/etc/terraform/.terraformrc`.

### 2.3 Two-Stage Security & Policy Parity
Failover never bypasses security governance:
1. **Static IaC Gate (`security_scan` stage):** Runs `wizcli iac scan` against raw HCL and `checkov` compliance checks.
2. **Resolved Plan Gate (`plan_security_gate` stage):** Converts `tfplan.binary` to `tfplan.json` and executes `wizcli iac scan` against the fully resolved resource graph before permitting `tf_apply`.

---

## 3. Day-1 Rollout Sequence

1. **Bootstrap Remote State & OIDC/WIF Trust:** Apply `azure-oidc-setup.tf`, `aws-oidc-setup.tf`, and/or `gcp-wif-setup.tf`.
2. **Migrate State Out of HCP Terraform:** Lock each HCP workspace and execute `./scripts/migrate-state-from-hcp.sh` to move state with SHA256 backups and zero-diff verification.
3. **Configure GitLab Variables & Guardrails:** Populate the masked/protected variables in `docs/DR-RUNBOOK.md`, protect `main`, and require peer approval on `production-dr`.
4. **Synchronize & Build the Air-Gapped Runner:** Run `./scripts/verify-mirror-sync.sh` against your production `.terraform.lock.hcl` files, update `docker/providers-mirror.tf`, build via `build_dr_runner_image`, and schedule monthly rebuilds (`0 2 1 * *`).
5. **Execute Baseline DR Drill:** Run `dr_drill_offline_check` in non-prod across Azure, AWS, GCP, and Wiz workspaces and verify Splunk HEC ingestion.

---

## 4. Incident Operations, Failback & Governance
Operational failover procedures, state lock verification commands, Splunk SPL queries, failback reconciliation steps, and the quarterly DR drill sign-off checklist are maintained in **`docs/DR-RUNBOOK.md`** for rapid incident execution.
