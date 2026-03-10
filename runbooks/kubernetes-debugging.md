# Kubernetes Debugging Runbook

**Last updated:** 2026-03-10  

---

## CrashLoopBackOff {#crashloopbackoff}

### What it means
The container is starting, crashing, and Kubernetes is restarting it with exponential back-off (10s, 20s, 40s, 80s, 160s, 300s cap). After 5 restarts the pod enters CrashLoopBackOff.

### Diagnosis

```bash
# 1. Identify crashing pods
kubectl get pods -n NAMESPACE | grep CrashLoopBackOff

# 2. Get the crash reason
kubectl describe pod <pod-name> -n NAMESPACE | grep -A 10 "Last State:"
# Key: Exit Code
#   0   = clean exit (wrong — container exiting when it shouldn't)
#   1   = application error
#   137 = OOMKill (memory limit exceeded)
#   143 = SIGTERM (graceful shutdown — check if health check is failing)

# 3. Get last crash logs
kubectl logs <pod-name> -n NAMESPACE --previous --tail=200

# 4. Get all container logs (init containers too)
kubectl logs <pod-name> -n NAMESPACE -c <container-name> --previous
```

### Common Exit Codes & Fixes

| Exit Code | Cause | Fix |
|---|---|---|
| 1 | Application crash | Check logs for exception/panic |
| 137 | OOMKilled | Increase memory limit or fix memory leak |
| 143 | Graceful kill | Liveness probe too aggressive; increase `initialDelaySeconds` |
| 126/127 | Container command not found | Fix `command`/`args` in pod spec |

### Remediation

```bash
# If a bad deploy: rollback immediately
kubectl rollout undo deployment/<name> -n NAMESPACE

# If OOMKill: temporarily increase memory limit
kubectl set resources deployment/<name> -n NAMESPACE \
  --limits=memory=1Gi --requests=memory=512Mi

# If startup too slow (liveness killing pod): increase probes
kubectl patch deployment <name> -n NAMESPACE --type=json \
  -p='[{"op":"replace","path":"/spec/template/spec/containers/0/livenessProbe/initialDelaySeconds","value":60}]'
```

---

## OOMKill Loop

### Symptoms
- Pod restarts with exit code `137`  
- `kubectl describe pod` shows `OOMKilled` under Last State  
- Datadog alert: `GKE Container OOMKilled`  

### Diagnosis

```bash
# Current memory usage
kubectl top pods -n NAMESPACE

# Memory limit set
kubectl get pod <pod-name> -n NAMESPACE -o json | \
  jq '.spec.containers[].resources'

# Historical memory from Datadog:
# Metrics > kubernetes.memory.usage{pod_name:<pod-name>} — look for growth trend

# Heap dump / profiling (if Java service):
kubectl exec -it <pod-name> -n NAMESPACE -- jcmd 1 VM.native_memory summary
```

### Remediation

```bash
# 1. Get baseline: what does the service actually use under load?
kubectl top pods -n NAMESPACE -l app=<app-label> --containers

# 2. Increase limit by 50% (do not set requests = limits — allows bursting):
kubectl set resources deployment/<name> -n NAMESPACE \
  --requests=memory=256Mi --limits=memory=768Mi

# 3. Create PR to update Kubernetes manifests with correct values — do not leave kubectl patch
# 4. If memory grows unboundedly: it's a memory leak — escalate to dev team
```

---

## Pending Pods

### Symptoms
- `kubectl get pods` shows `Pending` status  
- No container started yet  

### Diagnosis

```bash
# The Events section of describe tells you exactly why
kubectl describe pod <pod-name> -n NAMESPACE | grep -A 20 "Events:"

# Common messages and meaning:
# "Insufficient cpu"          → no node has enough free CPU
# "Insufficient memory"       → no node has enough free memory
# "did not match node selector" → nodeSelector pointing to non-existent label
# "0/3 nodes are available: 3 pod has unbound immediate PersistentVolumeClaims"
#                             → PVC not provisioned or wrong StorageClass
# "didn't match pod affinity/anti-affinity rules"
#                             → anti-affinity preventing scheduling
```

### Remediation

```bash
# Case 1: Resource pressure — check if CA is scaling up
kubectl -n kube-system logs -l component=cluster-autoscaler --tail=50 | grep -i "scale"

# Case 2: NodeSelector wrong
kubectl get nodes --show-labels | grep <expected-label>
# Fix nodeSelector in deployment spec

# Case 3: PVC unbound
kubectl get pvc -n NAMESPACE
kubectl describe pvc <pvc-name> -n NAMESPACE
# Fix: ensure StorageClass exists and PVC requests match available capacity

# Case 4: Resource requests too large to fit on any node
kubectl describe pod <pod-name> -n NAMESPACE | grep "Requests:" -A 5
# Reduce requests or migrate to a larger node pool machine type
```

---

## Liveness/Readiness Probe Failure

### Symptoms
- Pod shows `Running` but gets restarted periodically  
- Service has intermittent 502/503 errors  
- `kubectl describe pod` shows `Liveness probe failed` or `Readiness probe failed` in Events  

### Diagnosis

```bash
kubectl describe pod <pod-name> -n NAMESPACE | grep -A 5 "Liveness\|Readiness"

# Test probe manually from within the pod
kubectl exec -it <pod-name> -n NAMESPACE -- curl -v http://localhost:8080/healthz

# Check if the port/path is correct
kubectl get pod <pod-name> -n NAMESPACE -o json | \
  jq '.spec.containers[].livenessProbe'
```

### Common Fixes

```bash
# Increase initialDelaySeconds (pod takes longer to start than expected)
# Increase timeoutSeconds (health check response > 1s default)
# Check path matches actual health route
# Ensure probe port matches containerPort
```

---

## ImagePullBackOff / ErrImagePull

### Symptoms
- Pod stuck in `ImagePullBackOff` or `ErrImagePull`  
- New deployment not rolling out  

### Diagnosis

```bash
kubectl describe pod <pod-name> -n NAMESPACE | grep -A 10 "Events:"

# Common: "unauthorized: authentication required"
# → Artifact Registry permissions issue

# Check if image exists
gcloud artifacts docker images list REGION-docker.pkg.dev/PROJECT_ID/REPO \
  --filter="tags:latest"

# Check if GKE node SA has artifact registry reader role
gcloud projects get-iam-policy PROJECT_ID \
  --flatten="bindings[].members" \
  --filter="bindings.members:serviceAccount:NODE_SA_EMAIL" \
  --format="table(bindings.role)"
# Must include: roles/artifactregistry.reader
```

### Remediation

```bash
# Grant node SA access to Artifact Registry
gcloud projects add-iam-policy-binding PROJECT_ID \
  --member="serviceAccount:NODE_SA_EMAIL" \
  --role="roles/artifactregistry.reader"

# If image tag doesn't exist, revert to a known-good tag
kubectl set image deployment/<name> -n NAMESPACE \
  <container-name>=REGION-docker.pkg.dev/PROJECT_ID/REPO/IMAGE:KNOWN_GOOD_TAG
```

---

## Service Not Reachable

```bash
# Verify Service selector matches Pod labels
kubectl get svc api-service -n production -o yaml | grep selector -A 5
kubectl get pods -n production -l app=api-service --show-labels

# Verify Endpoints are populated (no Endpoints = selector mismatch or pods not Ready)
kubectl get endpoints api-service -n production

# Test connectivity from another pod
kubectl run debug --rm -it --image=curlimages/curl -n production -- \
  curl -v http://api-service:80/healthz

# Check NetworkPolicy isn't blocking
kubectl get networkpolicy -n production
```
