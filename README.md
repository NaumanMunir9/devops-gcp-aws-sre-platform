# devops-gcp-aws-sre-platform

> Production-grade SRE observability and incident response platform for multi-cloud managed service teams managing GKE/EKS at scale.

## Problem Statement

Managed cloud service teams operating at L3 complexity face a recurring failure pattern: reactive alerting catches incidents *after* customers notice, runbooks live in someone's head or a stale Confluence page, and SLO breaches accumulate silently until error budgets are exhausted. The root cause is almost never the technology — it's the absence of a coherent *proactive* SRE layer: codified SLI/SLO targets, Datadog monitors-as-code that alert below the error budget burn threshold, and incident response runbooks that any engineer on the team can execute under pressure at 2am.

This platform solves exactly that. It provisions a production-grade GKE cluster with embedded Datadog observability, implements SLO tracking with automated error budget burn-rate alerts, and ships a complete incident response runbook library aligned to P1/P2 SLA response times.

## Solution Overview

Terraform modules provision GKE (with Workload Identity, node auto-provisioning, and shielded nodes) and wire the Datadog Agent DaemonSet via Helm values injected from Terraform outputs. SLO definitions live in YAML and are enforced by `datadog_service_level_objective` Terraform resources — any change to SLO targets goes through code review. Incident response runbooks in `runbooks/` cover GKE node issues, pod OOMKill/CrashLoopBackOff diagnosis, Datadog alert triage, and P1/P2 escalation paths aligned to 15-min and 30-min SLA response windows.

## Architecture

### System Overview — Multi-Cloud SRE Platform

```mermaid
flowchart LR
    subgraph Internet["🌐 Internet / Clients"]
        UC[👤 End Users]
    end

    subgraph GCP["☁️ Google Cloud Platform"]
        subgraph VPC["🔒 VPC — Private Cluster"]
            subgraph GKE["☸️ GKE Cluster"]
                NP[📦 Node Pool\nWorkload Identity]
                DD_DS[🔍 Datadog Agent\nDaemonSet]
                APP[🚀 Application\nDeployments]
                HPA[⚖️ HPA\nAuto-scaling]
            end
            SVC[🌐 Services\nLoadBalancer]
            NAP[⚙️ Node Auto-Provisioning]
        end
        GCM[📊 GCP Cloud Monitoring\n+ Log Explorer]
        GSM[🔐 Secret Manager\nDD API Key]
    end

    subgraph AWS["☁️ AWS (Secondary)"]
        EKS[☸️ EKS Cluster\nWorkloads]
        CW[📊 CloudWatch]
    end

    subgraph Datadog["📈 Datadog SaaS"]
        MON[🔔 Monitors\nSLO Alerts]
        SLO_DD[📏 SLO Tracking\nError Budgets]
        DASH[📊 Dashboards]
        IRE[🚨 Incident Response\nincident.io Integration]
    end

    subgraph CICD["⚙️ CI/CD — GitHub Actions"]
        TF[🏗️ Terraform Plan/Apply]
        VAL[✅ tf validate + tflint]
    end

    UC --> SVC --> APP
    APP --> DD_DS
    DD_DS --> Datadog
    EKS --> Datadog
    Datadog --> IRE
    IRE --> |"P1 ≤15min / P2 ≤30min"| ONCALL[👷 On-Call Engineer]
    GCM --> Datadog
    CW --> Datadog
    CICD --> GKE
    GSM --> DD_DS
```

### Datadog SLO & Error Budget Flow

```mermaid
flowchart TB
    subgraph SLI["📏 SLI Collection"]
        M1[Request Success Rate\n99.9% target]
        M2[API P99 Latency\n< 500ms target]
        M3[Error Rate\n< 0.1% target]
    end

    subgraph SLO_CALC["📊 Error Budget Calculation"]
        EB[Error Budget\n= 1 - SLO target]
        BURN[Burn Rate\n= actual_errors / budget_per_window]
    end

    subgraph ALERTS["🔔 Burn Rate Alerts"]
        FA[Fast Burn Alert\nBurn > 14× over 1h\n→ P1 Page]
        SA[Slow Burn Alert\nBurn > 6× over 6h\n→ P2 Slack]
        EB_ALERT[Budget Exhausted\n< 10% remaining\n→ Feature Freeze]
    end

    M1 --> SLO_CALC
    M2 --> SLO_CALC
    M3 --> SLO_CALC
    EB --> BURN
    BURN --> FA --> |"Slack #incidents + PagerDuty"| ONCALL1[👷 On-Call Engineer]
    BURN --> SA --> |"Slack #sre-alerts"| ONCALL1
    EB --> EB_ALERT --> |"Engineering Lead"| LEAD[👔 Eng Lead]
```

### Incident Response Flow (P1/P2)

```mermaid
sequenceDiagram
    participant DD as 📈 Datadog
    participant INC as 🚨 incident.io
    participant SRE as 👷 On-Call SRE
    participant LEAD as 👔 Eng Lead
    participant SLACK as 💬 Slack

    DD->>INC: Alert fired (threshold breached)
    INC->>SRE: PagerDuty page (P1) or Slack (P2)
    Note over SRE: T+0: Acknowledge within SLA<br/>P1: 15min | P2: 30min

    SRE->>SLACK: Open war room: #inc-YYYY-MM-DD-<slug>
    SRE->>INC: Begin incident.io timeline
    SRE->>SRE: Run runbook (runbooks/)
    
    alt P1 — Customer Impact
        SRE->>LEAD: Escalate immediately
        LEAD->>SLACK: Stakeholder comms in #status
    end

    SRE->>SRE: Diagnose → Mitigate → Resolve
    SRE->>INC: Close incident + RCA
    SRE->>SRE: Write postmortem + update runbook
    INC->>DD: Resolve alert
```

### GKE Cluster Architecture

```mermaid
flowchart TB
    subgraph GKE_CLUSTER["☸️ GKE Private Cluster"]
        subgraph SYSTEM_POOL["⚙️ System Node Pool\ne2-standard-4 | 1–3 nodes"]
            KUBE_SYS[kube-system\nDNS + Proxy + DaemonSets]
        end

        subgraph APP_POOL["🚀 Application Node Pool\ne2-standard-8 | 1–10 nodes\nWorkload Identity enabled"]
            NS_PROD[production namespace\napp Deployments]
            NS_STAGING[staging namespace\napp Deployments]
        end

        subgraph OBS_POOL["🔍 Observability Node Pool\ne2-standard-4 | 1–3 nodes"]
            DD_AGENT[Datadog Agent\nDaemonSet]
        end

        HPA[⚖️ HPA\nCPU/Memory targets]
        PDB[🛡️ PodDisruptionBudget\nminAvailable=1]
        NP_CM[🔒 NetworkPolicy\ndefault-deny + allow rules]
    end

    WI[🔐 Workload Identity\nKSA → GSA binding]
    SM[🔐 Secret Manager\nDD_API_KEY + DD_APP_KEY]

    APP_POOL --> WI --> SM
    DD_AGENT --> SM
```

### CI/CD Pipeline

```mermaid
sequenceDiagram
    participant DEV as 👤 Engineer
    participant GH as 🐙 GitHub
    participant CI as ⚙️ CI (GitHub Actions)
    participant TF as 🏗️ Terraform Cloud
    participant GKE as ☸️ GKE

    DEV->>GH: git push / PR open
    GH->>CI: trigger: ci.yml
    CI->>CI: terraform fmt --check
    CI->>CI: terraform validate
    CI->>CI: tflint --recursive
    CI->>CI: checkov -d terraform/
    CI->>TF: terraform plan (speculative)
    TF-->>CI: plan output → PR comment

    DEV->>GH: merge to main
    GH->>CI: trigger: deploy.yml
    CI->>TF: terraform apply --auto-approve
    TF->>GKE: provision/update cluster
    CI->>GKE: kubectl apply -f kubernetes/
    CI->>GKE: helm upgrade datadog-agent helm/
```

## Tech Stack

| Layer | Technology |
|---|---|
| Cloud (Primary) | Google Cloud Platform (GKE, Secret Manager, Cloud Monitoring, Cloud Logging) |
| Cloud (Secondary) | AWS (EKS, CloudWatch) |
| IaC | Terraform 1.7+ (google 5.x, datadog 3.x providers) |
| Kubernetes | GKE 1.29, GKE Autopilot compatible |
| Observability | Datadog Agent 7.x, GCP Cloud Monitoring, Cloud Logging |
| Incident Response | incident.io + Slack integration |
| CI/CD | GitHub Actions (terraform validate + plan + apply) |
| Security | GKE Workload Identity, GCP Secret Manager, Shielded Nodes |
| Scripting | Bash, Python 3.12 |

## Prerequisites

- [ ] `gcloud` CLI installed and authenticated (`gcloud auth application-default login`)
- [ ] `kubectl` installed and configured
- [ ] `terraform` >= 1.7.0 installed
- [ ] `helm` >= 3.14 installed
- [ ] GCP project with billing enabled and required APIs activated
- [ ] Datadog account with API key and APP key
- [ ] GitHub repository with Actions enabled

## Quick Start

```bash
# 1. Clone the repo
git clone https://github.com/NaumanMunir9/devops-gcp-aws-sre-platform.git
cd devops-gcp-aws-sre-platform

# 2. Verify prerequisites
./scripts/prerequisites.sh

# 3. Initialise Terraform
cd terraform
terraform init

# 4. Configure variables (copy and edit)
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your GCP project, region, Datadog keys

# 5. Plan and apply
terraform plan -out=tfplan
terraform apply tfplan

# 6. Deploy Kubernetes workloads
cd ..
./scripts/deploy.sh
```

## Detailed Deployment Steps

### Step 1 — Enable GCP APIs

```bash
gcloud services enable \
  container.googleapis.com \
  secretmanager.googleapis.com \
  monitoring.googleapis.com \
  logging.googleapis.com \
  cloudresourcemanager.googleapis.com \
  --project="${GCP_PROJECT_ID}"
```

### Step 2 — Store Datadog Keys in Secret Manager

```bash
echo -n "${DATADOG_API_KEY}" | \
  gcloud secrets create datadog-api-key \
    --data-file=- \
    --replication-policy=automatic \
    --project="${GCP_PROJECT_ID}"

echo -n "${DATADOG_APP_KEY}" | \
  gcloud secrets create datadog-app-key \
    --data-file=- \
    --replication-policy=automatic \
    --project="${GCP_PROJECT_ID}"
```

### Step 3 — Terraform Init + Apply

```bash
cd terraform
terraform init -upgrade
terraform workspace new production || terraform workspace select production
terraform plan -var-file=terraform.tfvars -out=tfplan
terraform apply tfplan
```

### Step 4 — Configure kubectl

```bash
gcloud container clusters get-credentials \
  "$(terraform output -raw cluster_name)" \
  --region "$(terraform output -raw cluster_region)" \
  --project "${GCP_PROJECT_ID}"
```

### Step 5 — Deploy Kubernetes Manifests and Datadog Agent

```bash
# Apply namespaces and workloads
kubectl apply -f kubernetes/

# Deploy Datadog Agent via Helm
helm repo add datadog https://helm.datadoghq.com
helm repo update
helm upgrade --install datadog-agent datadog/datadog \
  -n datadog --create-namespace \
  -f helm/datadog/values.yaml \
  --set datadog.apiKey="$(gcloud secrets versions access latest \
    --secret=datadog-api-key --project=${GCP_PROJECT_ID})"
```

### Step 6 — Verify SLO Monitors

```bash
# Confirm Datadog monitors created via Terraform
cd terraform
terraform output datadog_monitor_ids

# Verify agent is reporting in Datadog UI:
# Infrastructure → Containers → filter by cluster
```

## Configuration Reference

| Variable | Description | Default | Required |
|---|---|---|---|
| `project_id` | GCP project ID | — | Yes |
| `region` | GCP region for GKE | `us-central1` | Yes |
| `cluster_name` | GKE cluster name | `sre-platform` | No |
| `environment` | Environment (`production`/`staging`) | `production` | Yes |
| `node_pool_min_count` | Min nodes in app pool | `1` | No |
| `node_pool_max_count` | Max nodes in app pool | `10` | No |
| `datadog_api_key_secret` | Secret Manager secret name for DD API key | `datadog-api-key` | Yes |
| `datadog_app_key_secret` | Secret Manager secret name for DD APP key | `datadog-app-key` | Yes |
| `slo_target` | SLO target percentage (0–100) | `99.9` | No |
| `alert_slack_channel` | Slack channel for P2 alerts | `#sre-alerts` | No |

## Architecture Decisions

- **Why GKE over GKE Autopilot:** Autopilot abstracts node-level access needed for Datadog DaemonSet host metrics collection. Standard mode with node auto-provisioning gives the same scaling benefits while preserving full observability.
- **Why Datadog monitors-as-code (Terraform) over UI-configured monitors:** UI monitors drift silently. Terraform `datadog_monitor` resources version-control alert thresholds, evaluation windows, and notification targets alongside the infrastructure they monitor — ensuring alerts survive cluster rebuilds.
- **Why Secret Manager over Kubernetes Secrets for Datadog keys:** Kubernetes Secrets are base64-encoded, not encrypted at rest by default. Secret Manager provides IAM-controlled access, audit logging, and automatic rotation hooks — critical for a key that grants read access to all infrastructure metrics.
- **Why Workload Identity over service account key files:** Key files in container images or ConfigMaps are a credential leak waiting to happen. Workload Identity federates Kubernetes service accounts directly to GCP IAM without any secret to rotate or store.
- **Why burn-rate alerts over threshold alerts:** Threshold alerts on absolute error counts produce false positives under low traffic (2 errors looks like 100% error rate on 2 requests). Burn-rate alerts evaluate error budget consumption speed — catching fast burns immediately and slow burns before they exhaust the monthly budget.

## Cost Estimate (Approximate)

| Resource | Monthly Cost |
|---|---|
| GKE cluster control plane | ~$73 |
| e2-standard-8 app nodes (3 avg) | ~$290 |
| e2-standard-4 system/obs nodes (2 avg) | ~$97 |
| Cloud Monitoring + Logging (moderate volume) | ~$50 |
| Secret Manager (2 secrets, 10K accesses) | ~$1 |
| Datadog Pro (per host, 3 hosts) | ~$135 |
| **Total** | **~$646/month** |

## Runbooks

| Runbook | Scenario | SLA |
|---|---|---|
| [P1 Incident Response](runbooks/incident-response-p1.md) | Complete service outage or data loss | 15 min response |
| [P2 Incident Response](runbooks/incident-response-p2.md) | Degraded performance, partial failure | 30 min response |
| [GKE Troubleshooting](runbooks/gke-troubleshooting.md) | Node issues, evictions, autoscaler problems | Diagnosis guide |
| [Kubernetes Debugging](runbooks/kubernetes-debugging.md) | Pod failures, OOMKill, CrashLoopBackOff | Diagnosis guide |

## Cleanup

```bash
# Destroy all Terraform-managed resources
./scripts/teardown.sh

# Manual cleanup if teardown fails
gcloud container clusters delete sre-platform --region us-central1
gcloud secrets delete datadog-api-key
gcloud secrets delete datadog-app-key
```

## Author

**Nauman Munir** — Senior DevOps & Cloud Engineer
- 🔗 [LinkedIn](https://www.linkedin.com/in/nauman-munir/)
- 💼 [Upwork](https://www.upwork.com/freelancers/~01bcb291153fc784dd?mp_source=share)
- 🐙 [GitHub](https://github.com/NaumanMunir9)

---
*Available for DevOps and Cloud Engineering engagements. Open to discussing your infrastructure challenges.*
