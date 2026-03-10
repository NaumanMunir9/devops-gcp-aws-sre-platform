#!/usr/bin/env bash
# deploy.sh — Full deploy: Terraform infrastructure + Kubernetes manifests + Datadog Agent
# Usage: ./scripts/deploy.sh [environment]
#   environment: production (default) | staging
set -euo pipefail

ENVIRONMENT="${1:-production}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

step() { echo -e "\n${BLUE}▶ $1${NC}"; }
success() { echo -e "${GREEN}✓ $1${NC}"; }
warn() { echo -e "${YELLOW}⚠  $1${NC}"; }
fail() { echo -e "${RED}✗ $1${NC}"; exit 1; }

# ---------------------------------------------------------------------------
# 0. Validate environment input
# ---------------------------------------------------------------------------
if [[ "$ENVIRONMENT" != "production" && "$ENVIRONMENT" != "staging" ]]; then
  fail "Unknown environment: $ENVIRONMENT. Use 'production' or 'staging'."
fi

step "Deploying GCP SRE Platform — Environment: $ENVIRONMENT"

# ---------------------------------------------------------------------------
# 1. Prerequisites check
# ---------------------------------------------------------------------------
step "Step 1 — Prerequisites check"
"$SCRIPT_DIR/prerequisites.sh" || fail "Prerequisites check failed. Fix issues before deploying."
success "Prerequisites OK"

# ---------------------------------------------------------------------------
# 2. Terraform — plan
# ---------------------------------------------------------------------------
step "Step 2 — Terraform plan"
cd "$REPO_ROOT/terraform"

terraform init -upgrade -input=false
terraform workspace new "$ENVIRONMENT" 2>/dev/null || terraform workspace select "$ENVIRONMENT"

terraform plan \
  -var="environment=$ENVIRONMENT" \
  -var="project_id=${GCP_PROJECT_ID:?GCP_PROJECT_ID must be set}" \
  -out=tfplan \
  -input=false

# ---------------------------------------------------------------------------
# 3. Production gate — require explicit confirmation
# ---------------------------------------------------------------------------
if [[ "$ENVIRONMENT" == "production" ]]; then
  warn "You are about to apply Terraform changes to PRODUCTION."
  echo ""
  read -r -p "Type 'yes' to continue with production deploy: " CONFIRM
  if [[ "$CONFIRM" != "yes" ]]; then
    fail "Deploy cancelled."
  fi
fi

# ---------------------------------------------------------------------------
# 4. Terraform — apply
# ---------------------------------------------------------------------------
step "Step 3 — Terraform apply"
terraform apply tfplan
success "Terraform apply complete"

# Capture outputs for kubectl configuration
CLUSTER_NAME=$(terraform output -raw cluster_name)
CLUSTER_REGION=$(terraform output -raw cluster_region 2>/dev/null || echo "${GCP_REGION:-us-central1}")

cd "$REPO_ROOT"

# ---------------------------------------------------------------------------
# 5. Configure kubectl
# ---------------------------------------------------------------------------
step "Step 4 — Configure kubectl"
gcloud container clusters get-credentials "$CLUSTER_NAME" \
  --region "$CLUSTER_REGION" \
  --project "${GCP_PROJECT_ID}"
success "kubectl context set for cluster: $CLUSTER_NAME"

# Verify cluster is reachable
kubectl cluster-info --request-timeout=10s
success "Cluster API server reachable"

# ---------------------------------------------------------------------------
# 6. Apply Kubernetes manifests
# ---------------------------------------------------------------------------
step "Step 5 — Apply Kubernetes manifests"
kubectl apply -f "$REPO_ROOT/kubernetes/namespace.yaml"
kubectl apply -f "$REPO_ROOT/kubernetes/configmap.yaml"
kubectl apply -f "$REPO_ROOT/kubernetes/deployment.yaml"
kubectl apply -f "$REPO_ROOT/kubernetes/service.yaml"
kubectl apply -f "$REPO_ROOT/kubernetes/hpa.yaml"
kubectl apply -f "$REPO_ROOT/kubernetes/monitoring/"
success "Kubernetes manifests applied"

# ---------------------------------------------------------------------------
# 7. Deploy Datadog Agent via Helm
# ---------------------------------------------------------------------------
step "Step 6 — Deploy Datadog Agent"

# Retrieve API key from Secret Manager
DD_API_KEY=$(gcloud secrets versions access latest \
  --secret="datadog-api-key" \
  --project="${GCP_PROJECT_ID}")

helm repo add datadog https://helm.datadoghq.com
helm repo update

helm upgrade --install datadog-agent datadog/datadog \
  --namespace datadog \
  --create-namespace \
  --values "$REPO_ROOT/kubernetes/monitoring/datadog-agent.yaml" \
  --set datadog.apiKey="$DD_API_KEY" \
  --set datadog.clusterName="$CLUSTER_NAME" \
  --set datadog.tags[0]="env:${ENVIRONMENT}" \
  --wait \
  --timeout 5m

success "Datadog Agent deployed"

# ---------------------------------------------------------------------------
# 8. Verify rollout
# ---------------------------------------------------------------------------
step "Step 7 — Verify rollout"

# Wait for application deployment to rollout
kubectl rollout status deployment/api-service -n production --timeout=300s
success "api-service rollout complete"

# Check Datadog agent DaemonSet
DD_DESIRED=$(kubectl get daemonset -n datadog datadog-agent -o jsonpath='{.status.desiredNumberScheduled}' 2>/dev/null || echo "0")
DD_READY=$(kubectl get daemonset -n datadog datadog-agent -o jsonpath='{.status.numberReady}' 2>/dev/null || echo "0")
echo "Datadog Agent: $DD_READY/$DD_DESIRED nodes ready"

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
step "Deploy complete"
echo ""
echo "  Environment:  $ENVIRONMENT"
echo "  Cluster:      $CLUSTER_NAME ($CLUSTER_REGION)"
echo "  Nodes:        $(kubectl get nodes --no-headers | wc -l | tr -d ' ')"
echo "  Pods (prod):  $(kubectl get pods -n production --no-headers | grep Running | wc -l | tr -d ' ') running"
echo ""
echo "  Datadog Dashboard: $(cd terraform && terraform output -raw 2>/dev/null || echo 'check Terraform outputs')"
echo ""
success "All systems operational."
