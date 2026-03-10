# P1 Incident Response Runbook

**SLA:** Acknowledge within **15 minutes** of alert firing  
**Severity:** Complete service outage, data loss risk, or SLO fast burn >14×  
**Last updated:** 2026-03-10  

---

## 0. Immediately on Page

```
1. Acknowledge PagerDuty alert (stops escalation clock)
2. Open Slack war room: #inc-YYYYMMDD-<short-description>
3. Post in war room: "ACK - [name] investigating. Joining."
4. Start incident.io timeline: /incident declare in Slack
5. Escalate to Engineering Lead immediately (do not wait for diagnosis)
```

**Template for war room opening message:**
```
🚨 P1 INCIDENT ACTIVE
Time: [UTC timestamp]
Alert: [Datadog monitor name / description]
Impact: [Customer-facing? Which service? Estimated blast radius?]
IC: [Your name]
Status: Investigating
```

---

## 1. Triage — First 5 Minutes

### 1.1 Check Datadog overview

```bash
# Open Datadog dashboards:
# - GKE SRE Overview: https://app.datadoghq.com/dashboard/
# - APM Services: https://app.datadoghq.com/apm/services
# - Infrastructure Map: https://app.datadoghq.com/infrastructure/map
```

Key questions to answer in the first 5 minutes:
- Is this a single service or cluster-wide?
- Is it GKE-side (node/pod) or application-side (code)?
- Is there a deployment or config change in the last 30 minutes?

### 1.2 Check GKE cluster health

```bash
# Configure kubectl for the affected cluster
gcloud container clusters get-credentials CLUSTER_NAME --region REGION --project PROJECT_ID

# Node status
kubectl get nodes -o wide

# Pods not running
kubectl get pods -A | grep -Ev "Running|Completed"

# Recent events (last 30 min)
kubectl get events -A --sort-by='.lastTimestamp' | tail -50
```

### 1.3 Check recent deployments

```bash
# Recent rollout history
kubectl rollout history deployment/api-service -n production

# Is there a failing rollout in progress?
kubectl rollout status deployment/api-service -n production --timeout=30s
```

---

## 2. Common P1 Scenarios & Remediation

### Scenario A: All Pods CrashLoopBackOff

```bash
# Identify affected pods
kubectl get pods -n production -l app=api-service

# Get last crash logs
kubectl logs deployment/api-service -n production --previous --tail=100

# Get describe for termination reason
kubectl describe pod <pod-name> -n production | grep -A 5 "Last State:"
```

**Likely causes:**
- Bad container image pushed (OOM from memory regression, startup crash)
- Missing required environment variable or secret
- Failed health check with wrong port/path

**Remediation — rollback:**
```bash
# Rollback to previous revision
kubectl rollout undo deployment/api-service -n production

# Verify rollout completes
kubectl rollout status deployment/api-service -n production

# Watch pods stabilise
kubectl get pods -n production -w
```

### Scenario B: All GKE Nodes NotReady

```bash
# Check node conditions
kubectl describe nodes | grep -A 10 "Conditions:"

# Check GKE node pool health in GCP Console
gcloud container node-pools describe app-pool --cluster=CLUSTER_NAME --region=REGION

# Check for GCP-side events
gcloud logging read 'resource.type="gke_nodepool" severity>=WARNING' \
  --project=PROJECT_ID --freshness=1h --format='table(timestamp, textPayload)'
```

**Remediation — drain and repair:**
```bash
# Cordon the problematic node (prevent new scheduling)
kubectl cordon <node-name>

# Drain existing pods with grace period
kubectl drain <node-name> --ignore-daemonsets --delete-emptydir-data --grace-period=60

# Force node repair via GKE
gcloud container clusters upgrade CLUSTER_NAME \
  --node-pool=app-pool \
  --region=REGION \
  --cluster-version=$(gcloud container clusters describe CLUSTER_NAME --region=REGION --format='value(currentMasterVersion)')
```

### Scenario C: Service Returning 5xx — Application Error Spike

```bash
# Check error rate in Datadog APM
# APM > Services > api-service > Errors tab

# Check application logs
kubectl logs -l app=api-service -n production --tail=200 | grep -i "error\|exception\|fatal"

# Check downstream dependencies (DB, external APIs)
kubectl exec -it deploy/api-service -n production -- sh -c "curl -s http://database-service/healthz"
```

### Scenario D: OOMKill Loop

```bash
# Identify OOMKilled pods
kubectl get pods -A -o json | jq '.items[] | select(.status.containerStatuses[]?.lastState.terminated.reason=="OOMKilled") | .metadata | {name, namespace}'

# Check actual memory usage vs limits
kubectl top pods -n production

# Temporary fix: increase memory limit
kubectl set resources deployment/api-service -n production \
  --limits=memory=1Gi --requests=memory=512Mi
```

---

## 3. Communication Templates

### War Room Updates (every 10 minutes)

```
🔴 UPDATE [HH:MM UTC]
Status: [Investigating / Identified / Mitigating / Resolved]
Impact: [Current customer impact description]
Root Cause: [Known / Under investigation]
Next update: [HH:MM UTC]
```

### Stakeholder Comms (Engineering Lead posts in #status)

```
Service Impact Notice — [Service Name]
Start time: [HH:MM UTC]
Status: Our team is actively working to resolve [brief description].
Customer impact: [What users may experience]
Next update: [time]
```

---

## 4. Resolution

```bash
# 1. Confirm service is healthy
kubectl get pods -n production
kubectl rollout status deployment/api-service -n production

# 2. Confirm SLO monitor resolved in Datadog
# 3. Post resolved message in war room and #status
# 4. Close incident.io timeline
# 5. Create postmortem (due within 24h for P1)
```

**Postmortem template:** See `runbooks/postmortem-template.md`

---

## 5. Escalation Matrix

| Role | Contact method | When to escalate |
|---|---|---|
| Engineering Lead | Slack DM + PagerDuty | Immediately on P1 |
| GCP Support | console.cloud.google.com/support | GKE/GCP-side platform failure |
| Datadog Support | app.datadoghq.com/help | Observability platform down |
| Customer Success | Slack #cs-alerts | External customer impact confirmed |
