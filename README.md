# argocd-gitops-platform

Production-ready GitOps bootstrap using the ArgoCD **App of Apps** pattern. One command installs ArgoCD and registers all platform tools as Applications — from that point the cluster is fully GitOps-driven.

## Architecture

```
  bootstrap/
  └── root-app.yaml          ← Single kubectl apply to start everything
        │
        ├── platform/argocd/         ArgoCD itself (self-managed)
        ├── platform/ingress-nginx/  Ingress controller
        ├── platform/cert-manager/   TLS certificates
        │
        ├── apps/dev/                ApplicationSets for dev workloads
        ├── apps/staging/            ApplicationSets for staging workloads
        └── apps/prod/               ApplicationSets for prod workloads
```

**Sync wave ordering** ensures dependencies deploy in the right sequence:
`cert-manager (wave 1) → ingress-nginx (wave 2) → ArgoCD (wave 3) → apps (wave 4+)`

## Quickstart

```bash
# 1. Install ArgoCD
kubectl create namespace argocd
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

# 2. Bootstrap — this single apply hands control to GitOps
kubectl apply -f bootstrap/root-app.yaml

# 3. Watch everything sync
argocd app list
```

## Multi-Tenant RBAC

Teams get namespace-scoped access. Platform team has cluster-wide admin.

```yaml
# rbac/policy.csv
p, role:platform-admin, applications, *,     */*, allow
p, role:team-a,         applications, sync,  team-a/*, allow
p, role:team-a,         applications, get,   team-a/*, allow
g, platform-admins,     role:platform-admin
g, team-a-engineers,    role:team-a
```

## Environment Promotion

Code promotion follows: `dev → staging → prod`

- **Dev**: auto-sync enabled, automated self-heal
- **Staging**: auto-sync enabled, manual promotion gate for prod
- **Prod**: manual sync only, requires approval via ArgoCD UI or CLI

## Notifications

ArgoCD Notifications sends Slack alerts on sync failures and health degradation.
Configure your webhook in `notifications/slack-secret.yaml`.

## Directory Structure

```
.
├── bootstrap/
│   └── root-app.yaml            # The one application to rule them all
├── platform/
│   ├── argocd/
│   │   ├── application.yaml     # ArgoCD manages itself
│   │   └── values.yaml          # ArgoCD Helm values
│   ├── ingress-nginx/
│   │   ├── application.yaml
│   │   └── values.yaml
│   └── cert-manager/
│       ├── application.yaml
│       └── values.yaml
├── apps/
│   ├── dev/
│   │   └── applicationset.yaml  # Generates apps from dev/ directory
│   ├── staging/
│   │   └── applicationset.yaml
│   └── prod/
│       └── applicationset.yaml
├── notifications/
│   ├── configmap.yaml           # Notification templates and triggers
│   └── slack-secret.yaml.example
├── rbac/
│   └── policy.csv               # ArgoCD RBAC policy
└── scripts/
    └── bootstrap.sh             # Installs ArgoCD + applies root app
```
