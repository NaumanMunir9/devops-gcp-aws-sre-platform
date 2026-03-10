# Architecture Diagrams — devops-gcp-aws-sre-platform

## 1. High-Level System Architecture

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
            SVC[🌐 Internal Load Balancer\n+ Cloud Armor]
            NAP[⚙️ Node Auto-Provisioning]
        end
        GCM[📊 Cloud Monitoring\n+ Log Explorer]
        GSM[🔐 Secret Manager\nDD API + APP Keys]
        GWorkspace[📧 Google Workspace\nAdmin Console]
    end

    subgraph AWS["☁️ AWS (Secondary)"]
        EKS[☸️ EKS Cluster]
        CW[📊 CloudWatch]
        ASM[🔐 AWS Secrets Manager]
    end

    subgraph Datadog["📈 Datadog SaaS"]
        MON[🔔 Monitors\nBurn-Rate Alerts]
        SLO_DD[📏 SLO Tracking\nError Budgets]
        DASH[📊 Dashboards\nAPM + Infra]
        IRE[🚨 incident.io\nIntegration]
    end

    subgraph CICD["⚙️ CI/CD — GitHub Actions"]
        TF_CI[🏗️ Terraform Plan/Apply]
        K8S_CI[☸️ kubectl apply]
    end

    UC --> SVC --> APP
    APP --> DD_DS
    NP --> DD_DS --> Datadog
    EKS --> Datadog
    GCM --> Datadog
    CW --> Datadog
    Datadog --> IRE --> |"P1 ≤15min\nP2 ≤30min"| ONCALL[👷 On-Call SRE]
    GSM --> DD_DS
    ASM --> EKS
    CICD --> GKE
    CICD --> EKS
```

## 2. GKE Cluster Topology

```mermaid
flowchart TB
    subgraph CLUSTER["☸️ GKE Private Cluster (us-central1)"]
        subgraph SYSTEM_POOL["⚙️ System Node Pool — e2-standard-4\n1–3 nodes | auto-repair + auto-upgrade"]
            KUBE_SYS[kube-system\nkube-dns | kube-proxy\nGKE metadata server]
        end

        subgraph APP_POOL["🚀 Application Node Pool — e2-standard-8\n1–10 nodes | Workload Identity | Shielded Nodes"]
            subgraph NS_PROD["production namespace"]
                APP_PROD[🚀 App Deployment\n3 replicas\nPDB: minAvailable=2]
                SVC_PROD[🌐 Service ClusterIP]
                HPA_PROD[⚖️ HPA\nCPU 70% / Mem 80%]
            end
            subgraph NS_STAGING["staging namespace"]
                APP_STG[🚀 App Deployment\n1 replica]
            end
        end

        subgraph OBS_POOL["🔍 Observability Node Pool — e2-standard-4\n1–3 nodes | taint: observability=true"]
            DD_DS[Datadog Agent\nDaemonSet\nAPM + NPM + Process]
            DD_CLUSTER[Datadog Cluster\nAgent\nKSM metrics]
        end

        NP_POLICY[🔒 NetworkPolicy\ndefault-deny-ingress\n+ allow rules per namespace]
    end

    WI[🔐 Workload Identity\nKSA → GSA → Secret Manager]
    PSP[🛡️ PodSecurityAdmission\nbaseline profile]

    APP_POOL --> WI
    OBS_POOL --> WI
```

## 3. Datadog SLO & Error Budget Architecture

```mermaid
flowchart TB
    subgraph SLI_SOURCES["📏 SLI Data Sources"]
        APM[🔍 APM Traces\nService success rate\n+ P99 latency]
        METRICS[📊 Infrastructure Metrics\nCPU, memory, disk, network]
        LOGS[📝 Log-based Metrics\nerror rate from log patterns]
        SYNTH[🌐 Synthetic Tests\nExternal availability\nevery 60s from 5 locations]
    end

    subgraph SLO_DEFS["📊 SLO Definitions (terraform/modules/datadog-monitoring)"]
        SLO1["SLO: API Availability\nTarget: 99.9%\nWindow: 30 days"]
        SLO2["SLO: API Latency\nTarget: P99 < 500ms\nWindow: 30 days"]
        SLO3["SLO: Error Rate\nTarget: < 0.1%\nWindow: 30 days"]
    end

    subgraph BURN_RATES["🔥 Burn Rate Alert Thresholds"]
        FB["Fast Burn\n14× budget rate\nover 1h window\n→ P1 Page"]
        SB["Slow Burn\n6× budget rate\nover 6h window\n→ P2 Slack + JIRA"]
        LOW_EB["Low Budget Remaining\n< 10% for month\n→ Engineering Lead"]
    end

    subgraph NOTIFICATIONS["🔔 Notification Channels"]
        PD[🚨 PagerDuty\nP1 on-call]
        SLACK[💬 Slack\n#sre-alerts or #incidents]
        JIRA[📋 JIRA\nAuto-create L2/L3 ticket]
        INC[🚨 incident.io\nWar room trigger]
    end

    APM --> SLO1 & SLO2
    METRICS --> SLO3
    LOGS --> SLO3
    SYNTH --> SLO1
    SLO1 & SLO2 & SLO3 --> BURN_RATES
    FB --> PD & INC
    SB --> SLACK & JIRA
    LOW_EB --> SLACK
```

## 4. Incident Response Workflow

```mermaid
sequenceDiagram
    participant DD as 📈 Datadog
    participant INC as 🚨 incident.io
    participant PD as 📟 PagerDuty
    participant SRE as 👷 On-Call SRE
    participant LEAD as 👔 Eng Lead
    participant JIRA as 📋 JIRA
    participant SLACK as 💬 Slack

    DD->>INC: Alert fired (burn rate threshold breached)
    
    alt P1 — Complete outage / data loss
        INC->>PD: Trigger PagerDuty escalation
        PD->>SRE: Phone + push notification
        Note over SRE: ACK within 15 minutes
        SRE->>SLACK: Create #inc-YYYYMMDD-<slug>
        SRE->>LEAD: Immediate escalation
        LEAD->>SLACK: Post stakeholder comms in #status
    else P2 — Degraded / partial outage
        INC->>SLACK: Post to #sre-alerts
        INC->>JIRA: Auto-create L2 ticket
        Note over SRE: ACK within 30 minutes
        SRE->>SLACK: Update #sre-alerts thread
    end

    SRE->>SRE: Execute runbook (runbooks/)
    SRE->>SRE: kubectl / gcloud / datadog investigation
    SRE->>INC: Update timeline entries
    SRE->>INC: Mark resolved + root cause
    SRE->>JIRA: Update ticket → Done
    SRE->>SRE: Write postmortem (24h for P1, 72h for P2)
    SRE->>SRE: Update runbook with lessons learned
    INC->>DD: Resolve alert
```

## 5. Terraform Module Dependency Graph

```mermaid
flowchart TB
    ROOT["🏗️ terraform/main.tf\n(root module)"]

    subgraph MODULES["📦 Modules"]
        GKE_MOD["modules/gke-cluster\n- google_container_cluster\n- google_container_node_pool\n- google_service_account (Workload Identity)\n- google_secret_manager_iam_binding"]

        DD_MOD["modules/datadog-monitoring\n- datadog_monitor (burn-rate alerts)\n- datadog_service_level_objective\n- datadog_dashboard (GKE overview)\n- datadog_synthetics_test"]

        ALERT_MOD["modules/alerting\n- datadog_monitor (infra alerts)\n- google_monitoring_alert_policy (GCP native)\n- google_monitoring_notification_channel"]
    end

    ROOT --> GKE_MOD
    ROOT --> DD_MOD
    ROOT --> ALERT_MOD

    GKE_MOD --> |"cluster_name\ncluster_endpoint\nnodepool_service_account"| DD_MOD
    GKE_MOD --> |"cluster_name\nproject_id"| ALERT_MOD
    DD_MOD --> |"monitor_ids\nslo_ids"| ROOT
    ALERT_MOD --> |"alert_policy_names"| ROOT
```
