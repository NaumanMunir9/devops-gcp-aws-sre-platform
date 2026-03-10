# GKE Troubleshooting Runbook

**Last updated:** 2026-03-10  

---

## Node Not Ready {#node-not-ready}

### Symptoms
- `kubectl get nodes` shows `NotReady` status  
- Datadog alert: `GKE Node NotReady`  
- Pods on the node move to `Pending` or `Terminating`  

### Diagnosis

```bash
# 1. Check node status and conditions
kubectl describe node <node-name> | grep -A 20 "Conditions:"

# Key conditions to check:
# MemoryPressure: False → if True, node is OOM
# DiskPressure:   False → if True, disk is full
# PIDPressure:    False → if True, too many processes
# Ready:          True  → if False, kubelet is unhealthy

# 2. Check kubelet logs on the node (via GCP Logs Explorer)
gcloud logging read \
  'resource.type="gce_instance" jsonPayload.SYSLOG_IDENTIFIER="kubelet" severity>=WARNING' \
  --project=PROJECT_ID --freshness=30m

# 3. Check for evicted pods
kubectl get pods -A | grep Evicted

# 4. Check GKE node events
kubectl get events -A | grep <node-name>
```

### Remediation

```bash
# Option 1: Cordon + drain (manual recovery)
kubectl cordon <node-name>
kubectl drain <node-name> --ignore-daemonsets --delete-emptydir-data --grace-period=60

# Wait for GKE auto-repair to replace the node (usually 5–10 min)
gcloud container operations list --filter="status=RUNNING" --project=PROJECT_ID

# Option 2: If auto-repair is not triggering after 10 min, manually delete the node:
kubectl delete node <node-name>
# GKE will provision a replacement automatically

# Option 3: Recreate the entire node pool (nuclear option — last resort)
gcloud container node-pools delete app-pool --cluster=CLUSTER_NAME --region=REGION
gcloud container node-pools create app-pool --cluster=CLUSTER_NAME --region=REGION \
  --machine-type=e2-standard-8 --num-nodes=3 --enable-autoscaling \
  --min-nodes=1 --max-nodes=10
```

---

## Node Disk Pressure

### Symptoms
- `kubectl describe node` shows `DiskPressure: True`  
- Pods being evicted from the node  

### Diagnosis

```bash
# Check disk usage on node (via GCP Monitoring)
gcloud monitoring metrics list --filter="metric.type:compute.googleapis.com/instance/disk/used_bytes"

# Check large images cached on nodes
kubectl debug node/<node-name> -it --image=ubuntu -- df -h /
```

### Remediation

```bash
# Remove unused Docker images and stopped containers (runs on node)
# This is handled automatically by GKE's image GC policy
# Tune GKE image GC threshold if needed (not configurable post-cluster-create)

# Short term: cordon the node and let GKE replace it
kubectl cordon <node-name>
kubectl drain <node-name> --ignore-daemonsets --delete-emptydir-data
kubectl delete node <node-name>
```

---

## Node Autoscaler Not Scaling Up

### Symptoms
- Pods stuck in `Pending` state  
- `kubectl describe pod` shows `Insufficient cpu` or `Insufficient memory`  
- Node count below max_count  

### Diagnosis

```bash
# Check Cluster Autoscaler logs
kubectl -n kube-system logs -l component=cluster-autoscaler --tail=100 | grep -i "scale up\|cannot\|unschedulable"

# Check CA status
kubectl -n kube-system describe configmap cluster-autoscaler-status | grep -A 20 "Status"

# Check if pending pod resource requests exceed node capacity
kubectl describe pod <pending-pod-name> -n NAMESPACE | grep -A 10 "Requests:"
# Compare against node allocatable:
kubectl describe node | grep -A 5 "Allocatable:"
```

### Common Root Causes

| Cause | Fix |
|---|---|
| Pod requests exceed any node size | Reduce pod resource requests or switch to larger machine type |
| `topologySpreadConstraints` too strict | Relax `whenUnsatisfiable: DoNotSchedule` → `ScheduleAnyway` in staging |
| Node pool at `max_node_count` | Increase `max_node_count` via Terraform |
| CA cooldown period | Wait 2–3 minutes; CA has a built-in scale-up cooldown |
| Pod affinity/anti-affinity unsatisfiable | Check `kubectl describe pod` Events for "didn't match" |

---

## GKE Upgrade Failure

### Symptoms
- Node pool upgrade stuck in `RUNNING` for >30 min  
- Nodes cycling repeatedly  
- `kubectl get nodes` shows mixed versions  

### Diagnosis

```bash
# Check upgrade operation status
gcloud container operations list \
  --filter="operationType=UPGRADE_NODES status=RUNNING" \
  --project=PROJECT_ID

# Check for PodDisruptionBudget blocking drain
kubectl get pdb -A
# PDB with ALLOWED DISRUPTIONS=0 will block upgrades

# Check if pods are terminating
kubectl get pods -A | grep Terminating
```

### Remediation

```bash
# If PDB is blocking: temporarily set minAvailable to 0 for upgrade only
# CAUTION: document this in the incident.io timeline
kubectl patch pdb api-service-pdb -n production -p '{"spec":{"minAvailable":0}}'
# RESTORE AFTER UPGRADE:
kubectl patch pdb api-service-pdb -n production -p '{"spec":{"minAvailable":2}}'

# If pods are stuck Terminating:
kubectl delete pod <pod-name> -n NAMESPACE --grace-period=0 --force
```

---

## GKE Control Plane Unavailable

Control plane outages in GKE are managed by Google. Data plane (nodes and pods) continues running without the control plane — existing workloads are unaffected.

```bash
# Verify it's a control plane issue (kubectl commands hang/fail)
kubectl get nodes --request-timeout=5s

# Check GCP Status
# https://status.cloud.google.com/

# Check GCP incident for your region:
gcloud logging read 'logName="projects/PROJECT_ID/logs/cloudaudit.googleapis.com%2Factivity"' \
  --freshness=1h --filter='resource.type="gke_cluster"' --limit=20

# If verified as GCP-side: open a P1 support ticket and update the war room
gcloud alpha support cases create \
  --project=PROJECT_ID \
  --description="GKE control plane unavailable — cluster CLUSTER_NAME region REGION" \
  --severity=S1
```
