#!/usr/bin/env bash
# =============================================================
# FinTech Cloud Migration — Deployment Automation Script
# Usage: ./scripts/deploy.sh [environment] [cloud] [action]
# Example: ./scripts/deploy.sh prod aws apply
# =============================================================

set -euo pipefail

# ─────────────────────────────────────────
# Colors & Helpers
# ─────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info()    { echo -e "${BLUE}[INFO]${NC}  $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}    $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
log_error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; }

# ─────────────────────────────────────────
# Argument Parsing
# ─────────────────────────────────────────
ENVIRONMENT="${1:-}"
CLOUD="${2:-}"
ACTION="${3:-plan}"

usage() {
  echo "Usage: $0 <environment> <cloud> [action]"
  echo ""
  echo "  environment : dev | staging | prod"
  echo "  cloud       : aws | azure | gcp | all"
  echo "  action      : plan | apply | destroy  (default: plan)"
  echo ""
  echo "Examples:"
  echo "  $0 prod aws plan"
  echo "  $0 staging azure apply"
  echo "  $0 prod all apply"
  exit 1
}

[[ -z "$ENVIRONMENT" || -z "$CLOUD" ]] && usage

# ─────────────────────────────────────────
# Validation
# ─────────────────────────────────────────
validate_inputs() {
  local valid_envs=("dev" "staging" "prod")
  local valid_clouds=("aws" "azure" "gcp" "all")
  local valid_actions=("plan" "apply" "destroy")

  if [[ ! " ${valid_envs[*]} " =~ " ${ENVIRONMENT} " ]]; then
    log_error "Invalid environment: $ENVIRONMENT. Must be: ${valid_envs[*]}"
    exit 1
  fi

  if [[ ! " ${valid_clouds[*]} " =~ " ${CLOUD} " ]]; then
    log_error "Invalid cloud: $CLOUD. Must be: ${valid_clouds[*]}"
    exit 1
  fi

  if [[ ! " ${valid_actions[*]} " =~ " ${ACTION} " ]]; then
    log_error "Invalid action: $ACTION. Must be: ${valid_actions[*]}"
    exit 1
  fi

  # Production safeguard
  if [[ "$ENVIRONMENT" == "prod" && "$ACTION" == "destroy" ]]; then
    log_error "DESTROY on production is not allowed via this script!"
    exit 1
  fi

  # Production confirmation
  if [[ "$ENVIRONMENT" == "prod" && "$ACTION" == "apply" ]]; then
    log_warn "You are about to APPLY changes to PRODUCTION!"
    read -rp "Type 'yes-i-am-sure' to continue: " confirm
    [[ "$confirm" != "yes-i-am-sure" ]] && { log_error "Aborted."; exit 1; }
  fi
}

# ─────────────────────────────────────────
# Prerequisite Checks
# ─────────────────────────────────────────
check_prerequisites() {
  log_info "Checking prerequisites..."
  local tools=("terraform" "kubectl" "helm" "aws" "az" "gcloud")
  local missing=()

  for tool in "${tools[@]}"; do
    if ! command -v "$tool" &>/dev/null; then
      missing+=("$tool")
    fi
  done

  if [[ ${#missing[@]} -gt 0 ]]; then
    log_error "Missing tools: ${missing[*]}"
    exit 1
  fi
  log_success "All prerequisites found."
}

# ─────────────────────────────────────────
# Terraform Deploy
# ─────────────────────────────────────────
deploy_terraform() {
  local cloud_dir="terraform/$1"
  log_info "Running Terraform $ACTION for $1 ($ENVIRONMENT)..."

  pushd "$cloud_dir" > /dev/null

  terraform init -input=false

  if [[ "$ACTION" == "plan" ]]; then
    terraform plan \
      -var="environment=$ENVIRONMENT" \
      -out="tfplan-${ENVIRONMENT}-$(date +%Y%m%d%H%M%S)"
  elif [[ "$ACTION" == "apply" ]]; then
    terraform apply \
      -var="environment=$ENVIRONMENT" \
      -auto-approve \
      -input=false
  fi

  popd > /dev/null
  log_success "Terraform $ACTION completed for $1."
}

# ─────────────────────────────────────────
# Kubernetes Deploy (Helm)
# ─────────────────────────────────────────
deploy_kubernetes() {
  log_info "Deploying Kubernetes workloads via Helm..."

  local namespace="fintech"
  [[ "$ENVIRONMENT" != "prod" ]] && namespace="fintech-${ENVIRONMENT}"

  helm upgrade --install fintech-app \
    ./kubernetes/helm/fintech-app \
    --namespace "$namespace" \
    --create-namespace \
    --values ./kubernetes/helm/fintech-app/values.yaml \
    --atomic \
    --timeout 10m \
    --wait

  log_success "Helm deployment complete. Namespace: $namespace"
}

# ─────────────────────────────────────────
# Smoke Tests
# ─────────────────────────────────────────
run_smoke_tests() {
  log_info "Running smoke tests for $ENVIRONMENT..."

  local namespace="fintech"
  [[ "$ENVIRONMENT" != "prod" ]] && namespace="fintech-${ENVIRONMENT}"

  kubectl wait --for=condition=available deployment/fintech-app \
    -n "$namespace" --timeout=120s

  # Check pod health
  local ready_pods
  ready_pods=$(kubectl get pods -n "$namespace" \
    -l app.kubernetes.io/name=fintech-app \
    --field-selector=status.phase=Running --no-headers | wc -l)

  if [[ "$ready_pods" -lt 1 ]]; then
    log_error "No running pods found! Smoke test FAILED."
    exit 1
  fi

  log_success "Smoke tests passed. Running pods: $ready_pods"
}

# ─────────────────────────────────────────
# Main
# ─────────────────────────────────────────
main() {
  log_info "FinTech Deployment Script"
  log_info "Environment: $ENVIRONMENT | Cloud: $CLOUD | Action: $ACTION"
  echo "────────────────────────────────────────"

  validate_inputs
  check_prerequisites

  case "$CLOUD" in
    aws)
      deploy_terraform aws
      [[ "$ACTION" == "apply" ]] && deploy_kubernetes
      ;;
    azure)
      deploy_terraform azure
      ;;
    gcp)
      deploy_terraform gcp
      ;;
    all)
      deploy_terraform aws
      deploy_terraform azure
      deploy_terraform gcp
      [[ "$ACTION" == "apply" ]] && deploy_kubernetes
      ;;
  esac

  [[ "$ACTION" == "apply" ]] && run_smoke_tests

  echo "────────────────────────────────────────"
  log_success "All done! Environment: $ENVIRONMENT | Cloud: $CLOUD"
}

main "$@"
