#!/usr/bin/env bash
# prerequisites.sh — verify all required tools and credentials are present
# Usage: ./scripts/prerequisites.sh
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

ERRORS=0
check() {
  local name="$1" cmd="$2" min_version="$3"
  if ! command -v "$cmd" &>/dev/null; then
    echo -e "${RED}✗ $name not found${NC} — install: $4"
    ERRORS=$((ERRORS + 1))
  else
    echo -e "${GREEN}✓ $name$([ -n "$min_version" ] && echo " ($($cmd --version 2>&1 | head -1))" || true)${NC}"
  fi
}

echo "=== GCP SRE Platform — Prerequisites Check ==="
echo ""

check "gcloud CLI"    "gcloud"     "" "https://cloud.google.com/sdk/docs/install"
check "kubectl"       "kubectl"    "" "https://kubernetes.io/docs/tasks/tools/"
check "Terraform"     "terraform"  "" "https://developer.hashicorp.com/terraform/downloads"
check "helm"          "helm"       "" "https://helm.sh/docs/intro/install/"
check "jq"            "jq"         "" "apt install jq / brew install jq"
check "tflint"        "tflint"     "" "https://github.com/terraform-linters/tflint#installation"
check "checkov"       "checkov"    "" "pip install checkov"

echo ""
echo "=== GCP Authentication ==="
echo ""

if gcloud auth list --filter=status:ACTIVE --format="value(account)" 2>/dev/null | grep -q "@"; then
  ACTIVE_ACCOUNT=$(gcloud auth list --filter=status:ACTIVE --format="value(account)" 2>/dev/null | head -1)
  echo -e "${GREEN}✓ Active gcloud account: $ACTIVE_ACCOUNT${NC}"
else
  echo -e "${RED}✗ No active gcloud account. Run: gcloud auth application-default login${NC}"
  ERRORS=$((ERRORS + 1))
fi

if gcloud auth application-default print-access-token &>/dev/null; then
  echo -e "${GREEN}✓ Application Default Credentials (ADC) configured${NC}"
else
  echo -e "${YELLOW}⚠  ADC not set. Run: gcloud auth application-default login${NC}"
  ERRORS=$((ERRORS + 1))
fi

echo ""
echo "=== GCP Project ==="
echo ""

PROJECT_ID="${GCP_PROJECT_ID:-$(gcloud config get-value project 2>/dev/null || echo '')}"
if [[ -z "$PROJECT_ID" ]]; then
  echo -e "${RED}✗ GCP_PROJECT_ID not set and no default project configured${NC}"
  echo "   Set it: export GCP_PROJECT_ID=your-project-id"
  ERRORS=$((ERRORS + 1))
else
  echo -e "${GREEN}✓ GCP project: $PROJECT_ID${NC}"

  # Check required APIs
  echo ""
  echo "=== Required GCP APIs ==="
  REQUIRED_APIS=(
    "container.googleapis.com"
    "secretmanager.googleapis.com"
    "monitoring.googleapis.com"
    "logging.googleapis.com"
    "cloudresourcemanager.googleapis.com"
  )
  for api in "${REQUIRED_APIS[@]}"; do
    STATUS=$(gcloud services list --filter="name:$api" --format="value(state)" \
      --project="$PROJECT_ID" 2>/dev/null || echo "UNKNOWN")
    if [[ "$STATUS" == "ENABLED" ]]; then
      echo -e "${GREEN}✓ $api${NC}"
    else
      echo -e "${YELLOW}⚠  $api not enabled — run: gcloud services enable $api --project=$PROJECT_ID${NC}"
    fi
  done
fi

echo ""
echo "=== Datadog Credentials ==="
echo ""

if [[ -n "${DATADOG_API_KEY:-}" ]] && [[ -n "${DATADOG_APP_KEY:-}" ]]; then
  echo -e "${GREEN}✓ DATADOG_API_KEY and DATADOG_APP_KEY are set${NC}"
else
  echo -e "${YELLOW}⚠  DATADOG_API_KEY and/or DATADOG_APP_KEY not set as environment variables${NC}"
  echo "   These are required for Terraform to manage Datadog resources."
  echo "   Set them: export DATADOG_API_KEY=... && export DATADOG_APP_KEY=..."
  ERRORS=$((ERRORS + 1))
fi

echo ""
echo "=== Terraform Validation ==="
echo ""

if [[ -f "terraform/variables.tf" ]]; then
  cd terraform
  terraform init -backend=false -input=false -no-color &>/dev/null && \
    echo -e "${GREEN}✓ terraform init (no-backend)${NC}" || \
    echo -e "${RED}✗ terraform init failed${NC}"
  terraform validate -no-color && \
    echo -e "${GREEN}✓ terraform validate${NC}" || \
    echo -e "${RED}✗ terraform validate failed${NC}"
  cd ..
fi

echo ""
if [[ $ERRORS -eq 0 ]]; then
  echo -e "${GREEN}All prerequisites satisfied. Ready to deploy.${NC}"
else
  echo -e "${RED}$ERRORS prerequisite(s) not met. Resolve issues above before deploying.${NC}"
  exit 1
fi
