#!/usr/bin/env bash
# teardown.sh — Destroy all resources for an environment.
# Usage: ./scripts/teardown.sh [environment]
# WARNING: This is irreversible. All GKE clusters, Kubernetes workloads, and
#          Datadog monitors for the specified environment will be permanently deleted.
set -euo pipefail

ENVIRONMENT="${1:-staging}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
NC='\033[0m'

# ---------------------------------------------------------------------------
# 0. Safety gate — never silently destroy production
# ---------------------------------------------------------------------------
echo ""
echo -e "${RED}╔══════════════════════════════════════════════════════════════════╗${NC}"
echo -e "${RED}║              ⚠  DESTRUCTIVE OPERATION — TEARDOWN  ⚠            ║${NC}"
echo -e "${RED}╚══════════════════════════════════════════════════════════════════╝${NC}"
echo ""
echo "  Environment:  $ENVIRONMENT"
echo "  Project:      ${GCP_PROJECT_ID:-NOT SET}"
echo ""
echo "  This will permanently destroy:"
echo "    - GKE cluster and all node pools"
echo "    - All Kubernetes workloads and data"
echo "    - Datadog monitors, SLOs, and dashboards"
echo "    - GCP Cloud Monitoring alert policies"
echo "    - VPC, subnets, NAT, and all networking"
echo ""

if [[ "$ENVIRONMENT" == "production" ]]; then
  echo -e "${RED}PRODUCTION TEARDOWN REQUIRES DOUBLE CONFIRMATION${NC}"
  echo ""
  read -r -p "Type the environment name to confirm: " CONFIRM1
  if [[ "$CONFIRM1" != "production" ]]; then
    echo "Teardown cancelled."
    exit 0
  fi
  read -r -p "Type 'DESTROY PRODUCTION' to proceed: " CONFIRM2
  if [[ "$CONFIRM2" != "DESTROY PRODUCTION" ]]; then
    echo "Teardown cancelled."
    exit 0
  fi
else
  read -r -p "Type 'yes' to destroy $ENVIRONMENT environment: " CONFIRM
  if [[ "$CONFIRM" != "yes" ]]; then
    echo "Teardown cancelled."
    exit 0
  fi
fi

echo ""
echo -e "${YELLOW}Starting teardown of $ENVIRONMENT...${NC}"

# ---------------------------------------------------------------------------
# 1. Remove Helm releases (graceful before Terraform destroys nodes)
# ---------------------------------------------------------------------------
echo ""
echo "▶ Step 1 — Remove Helm releases"

if command -v helm &>/dev/null; then
  # Configure kubectl for the target cluster (may already be configured)
  CLUSTER_NAME="${CLUSTER_NAME:-sre-platform}"
  CLUSTER_REGION="${GCP_REGION:-us-central1}"

  gcloud container clusters get-credentials "$CLUSTER_NAME" \
    --region "$CLUSTER_REGION" \
    --project "${GCP_PROJECT_ID}" 2>/dev/null || echo "  kubectl config not updated (cluster may already be gone)"

  helm uninstall datadog-agent -n datadog 2>/dev/null && \
    echo "  ✓ Datadog Helm release removed" || \
    echo "  ⚠  Datadog release not found (already removed or cluster gone)"
fi

# ---------------------------------------------------------------------------
# 2. Terraform destroy
# ---------------------------------------------------------------------------
echo ""
echo "▶ Step 2 — Terraform destroy"
cd "$REPO_ROOT/terraform"

terraform workspace select "$ENVIRONMENT" 2>/dev/null || {
  echo "  Workspace $ENVIRONMENT not found — skipping Terraform destroy"
  exit 0
}

terraform destroy \
  -var="environment=$ENVIRONMENT" \
  -var="project_id=${GCP_PROJECT_ID:?GCP_PROJECT_ID must be set}" \
  -auto-approve \
  -input=false

echo -e "${GREEN}✓ Terraform destroy complete${NC}"

# ---------------------------------------------------------------------------
# 3. Delete Terraform workspace (optional cleanup)
# ---------------------------------------------------------------------------
terraform workspace select default
terraform workspace delete "$ENVIRONMENT" 2>/dev/null || true
echo "  ✓ Terraform workspace deleted"

# ---------------------------------------------------------------------------
# 4. Manual cleanup reminder
# ---------------------------------------------------------------------------
echo ""
echo "=== Manual cleanup checklist ==="
echo ""
echo "  □ GCS backend bucket: gs://<YOUR_TF_STATE_BUCKET>/terraform/sre-platform/${ENVIRONMENT}"
echo "    Delete if you no longer need the state:"
echo "    gcloud storage rm -r gs://<bucket>/terraform/sre-platform/${ENVIRONMENT}"
echo ""
echo "  □ Secret Manager secrets (kept to avoid accidental key deletion):"
echo "    gcloud secrets delete datadog-api-key --project=${GCP_PROJECT_ID}"
echo "    gcloud secrets delete datadog-app-key  --project=${GCP_PROJECT_ID}"
echo ""
echo -e "${GREEN}Teardown of $ENVIRONMENT complete.${NC}"
