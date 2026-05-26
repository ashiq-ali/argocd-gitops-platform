#!/usr/bin/env bash
# bootstrap.sh — one-command ArgoCD GitOps platform bootstrap
#
# Usage:
#   ./scripts/bootstrap.sh
#   ARGOCD_VERSION=2.11.0 ./scripts/bootstrap.sh   # pin a version
#
# What this does:
#   1. Verifies prerequisites (kubectl, helm, gh)
#   2. Installs ArgoCD into the argocd namespace
#   3. Applies the root Application (App of Apps)
#   4. Waits for ArgoCD to become healthy
#   5. Prints the initial admin password and UI URL
set -euo pipefail

# ── Configuration ─────────────────────────────────────────────────────────────
ARGOCD_VERSION="${ARGOCD_VERSION:-2.11.3}"
ARGOCD_NAMESPACE="${ARGOCD_NAMESPACE:-argocd}"
ARGOCD_HELM_CHART_VERSION="${ARGOCD_HELM_CHART_VERSION:-6.7.11}"
REPO_URL="${REPO_URL:-https://github.com/ashiq-ali/argocd-gitops-platform}"
ROOT_APP_PATH="${ROOT_APP_PATH:-bootstrap/root-app.yaml}"
WAIT_TIMEOUT="${WAIT_TIMEOUT:-300}"

# ── Colours ───────────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; NC='\033[0m'

log()  { echo -e "${GREEN}[bootstrap]${NC} $*"; }
warn() { echo -e "${YELLOW}[bootstrap]${NC} $*"; }
err()  { echo -e "${RED}[bootstrap]${NC} $*" >&2; exit 1; }
step() { echo -e "\n${BLUE}══════════════════════════════════════════${NC}"; \
         echo -e "${BLUE}  $*${NC}"; \
         echo -e "${BLUE}══════════════════════════════════════════${NC}"; }

# ── Prerequisites ─────────────────────────────────────────────────────────────
check_prerequisites() {
  step "Checking prerequisites"
  local missing=()
  for cmd in kubectl helm; do
    if ! command -v "$cmd" &>/dev/null; then
      missing+=("$cmd")
    fi
  done
  if [[ ${#missing[@]} -gt 0 ]]; then
    err "Missing required tools: ${missing[*]}"
  fi
  log "kubectl version: $(kubectl version --client --short 2>/dev/null || kubectl version --client)"
  log "helm version:    $(helm version --short)"
}

# ── Cluster connectivity ───────────────────────────────────────────────────────
check_cluster() {
  step "Verifying cluster connectivity"
  kubectl cluster-info --request-timeout=10s || err "Cannot reach cluster — check your kubeconfig"
  log "Cluster reachable ✓"
}

# ── ArgoCD install ─────────────────────────────────────────────────────────────
install_argocd() {
  step "Installing ArgoCD ${ARGOCD_HELM_CHART_VERSION} into namespace '${ARGOCD_NAMESPACE}'"

  kubectl get namespace "${ARGOCD_NAMESPACE}" &>/dev/null || \
    kubectl create namespace "${ARGOCD_NAMESPACE}"

  helm repo add argo https://argoproj.github.io/argo-helm --force-update
  helm repo update argo

  if helm status argocd -n "${ARGOCD_NAMESPACE}" &>/dev/null; then
    warn "ArgoCD already installed — upgrading"
    helm upgrade argocd argo/argo-cd \
      --namespace "${ARGOCD_NAMESPACE}" \
      --version "${ARGOCD_HELM_CHART_VERSION}" \
      --wait \
      --timeout 10m \
      --set 'configs.params.server\.insecure=false' \
      --set 'server.replicas=2' \
      --set 'applicationSet.replicaCount=2'
  else
    helm install argocd argo/argo-cd \
      --namespace "${ARGOCD_NAMESPACE}" \
      --version "${ARGOCD_HELM_CHART_VERSION}" \
      --wait \
      --timeout 10m \
      --set 'configs.params.server\.insecure=false' \
      --set 'server.replicas=2' \
      --set 'applicationSet.replicaCount=2'
  fi

  log "ArgoCD installed ✓"
}

# ── Root Application ───────────────────────────────────────────────────────────
apply_root_app() {
  step "Applying root Application (App of Apps)"
  kubectl apply -f "${ROOT_APP_PATH}" -n "${ARGOCD_NAMESPACE}"
  log "Root Application applied ✓"
}

# ── Wait for health ───────────────────────────────────────────────────────────
wait_for_argocd() {
  step "Waiting for ArgoCD server to become ready (timeout: ${WAIT_TIMEOUT}s)"
  kubectl rollout status deployment/argocd-server \
    -n "${ARGOCD_NAMESPACE}" \
    --timeout="${WAIT_TIMEOUT}s"
  log "ArgoCD server ready ✓"
}

# ── Print access info ─────────────────────────────────────────────────────────
print_access_info() {
  step "Bootstrap complete 🎉"

  local password
  password=$(kubectl -n "${ARGOCD_NAMESPACE}" get secret argocd-initial-admin-secret \
    -o jsonpath='{.data.password}' 2>/dev/null | base64 -d || echo "<already rotated>")

  echo ""
  echo -e "  ${GREEN}ArgoCD UI${NC}      https://argocd.example.com  (or port-forward below)"
  echo -e "  ${GREEN}Username${NC}       admin"
  echo -e "  ${GREEN}Password${NC}       ${password}"
  echo ""
  echo "  Port-forward (if ingress not yet ready):"
  echo "    kubectl port-forward svc/argocd-server -n ${ARGOCD_NAMESPACE} 8080:443"
  echo "    open https://localhost:8080"
  echo ""
  warn "Rotate the admin password immediately:"
  echo "    argocd login localhost:8080 --username admin --password '${password}' --insecure"
  echo "    argocd account update-password"
  echo ""
  log "Watch sync progress:"
  echo "    kubectl get applications -n ${ARGOCD_NAMESPACE} -w"
}

# ── Main ──────────────────────────────────────────────────────────────────────
main() {
  log "Starting ArgoCD GitOps platform bootstrap"
  log "Repo: ${REPO_URL}"

  check_prerequisites
  check_cluster
  install_argocd
  apply_root_app
  wait_for_argocd
  print_access_info
}

main "$@"
