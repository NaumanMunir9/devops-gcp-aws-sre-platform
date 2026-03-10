# P2 Incident Response Runbook

**SLA:** Acknowledge within **30 minutes** of alert firing  
**Severity:** Degraded performance, partial failure, SLO slow burn >6×, elevated error rate  
**Last updated:** 2026-03-10  

---

## 0. Immediately on Alert

```
1. Acknowledge Slack alert in #sre-alerts / #incidents
2. Post acknowledgement: "ACK - [name] investigating. Will update in 15 min."
3. Open JIRA ticket (auto-created by Datadog → JIRA integration, or create manually)
4. Start incident.io timeline if needed: /incident declare severity:minor
```

---

## 1. Triage — First 10 Minutes

### 1.1 Assess blast radius

- Is this affecting 100% of users or a % (canary, single region, single endpoint)?
- Is there a recent deployment? Check GitHub `main` branch commits in the last 2 hours.
- Is it consistent or intermittent?

### 1.2 Datadog checks

```bash
# APM Services — check error rate and P99 latency
# https://app.datadoghq.com/apm/services

# Infrastructure — check node and pod metrics
kubectl top nodes
kubectl top pods -n production

# Check HPA status — are we hitting max replicas?
kubectl get hpa -n production
kubectl describe hpa api-service -n production
```

### 1.3 Check Kubernetes pod health

```bash
# Any pods not Running?
kubectl get pods -n production -o wide

# Any pending pods that can't schedule?
kubectl get pods -n production | grep Pending
kubectl describe pod <pending-pod> -n production | grep -A 10 "Events:"
```

---

## 2. Common P2 Scenarios & Remediation

### Scenario A: Elevated Error Rate (< total outage)

```bash
# Check which endpoints are failing
kubectl logs -l app=api-service -n production --since=30m | grep '"status":5' | head -50

# Check if downstream dependency is causing errors
kubectl logs -l app=api-service -n production --since=30m | grep -i "connection refused\|timeout\|unavailable"
```

**If a downstream service is causing errors:** Open P2 ticket against that service team.  
**If a recent deploy is the cause:** Consider rollback (see P1 runbook Scenario A).

### Scenario B: High Latency / P99 Spike

```bash
# Check HPA — might need more replicas
kubectl get hpa api-service -n production
# If at max replicas and CPU > threshold, temporarily increase maxReplicas:
kubectl patch hpa api-service -n production -p '{"spec":{"maxReplicas":30}}'

# Check for slow database queries in Datadog APM Traces
# Filter by service:database duration:>500ms

# Check if a specific pod is slow (uneven distribution)
kubectl top pods -n production -l app=api-service
```

### Scenario C: Memory Pressure / OOMKill Risk

```bash
# Check memory usage
kubectl top pods -n production

# Check node memory pressure
kubectl describe nodes | grep -A 5 "MemoryPressure"

# If pods approaching limit, temporarily increase:
kubectl set resources deployment/api-service -n production \
  --limits=memory=768Mi --requests=memory=384Mi
# NOTE: Create a PR to make this permanent if validated
```

### Scenario D: Node Scaling Lag (Pending Pods)

```bash
# GKE CA should auto-provision nodes. Check CA logs:
kubectl -n kube-system logs -l component=cluster-autoscaler --tail=50

# Check if pending pods have resource requests that exceed any node size
kubectl describe pod <pending-pod> -n production | grep -A 5 "Requests:"

# Force a describe of the CA status ConfigMap
kubectl -n kube-system describe configmap cluster-autoscaler-status
```

---

## 3. Update Cadence

For P2 incidents: update #sre-alerts thread every **30 minutes**.

```
🟡 UPDATE [HH:MM UTC]
Status: [Investigating / Identified / Mitigating]
Cause: [If known]
Impact: [Current degradation level]
Next update: [HH:MM UTC]
```

---

## 4. Resolution

```bash
# 1. Confirm metrics returned to baseline in Datadog
# 2. Close JIRA ticket with resolution details
# 3. Close incident.io timeline (if opened)
# 4. Post resolved update in #sre-alerts thread
# 5. Write brief postmortem for JIRA if root cause was non-trivial
#    (P2 postmortem due within 72h)
```
