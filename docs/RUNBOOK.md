# Runbook: FinTech Cloud Migration

## Table of Contents
1. [Incident Response](#incident-response)
2. [Deployment Procedures](#deployment-procedures)
3. [Rollback Procedures](#rollback-procedures)
4. [Scaling Operations](#scaling-operations)
5. [SLI/SLO Definitions](#slislo-definitions)

---

## Incident Response

### Severity Levels

| Level | Response Time | Example |
|-------|--------------|---------|
| SEV1 - Critical | < 15 min | Production down, data loss |
| SEV2 - High | < 30 min | Degraded service, SLO breach |
| SEV3 - Medium | < 2 hrs | Non-critical feature broken |
| SEV4 - Low | Next business day | Minor bugs |

### Incident Response Steps

1. **Detect** — Alert fires via PagerDuty or Slack
2. **Acknowledge** — On-call engineer acknowledges within SLA
3. **Assess** — Determine severity and impact scope
4. **Communicate** — Post in `#incidents` channel with status
5. **Mitigate** — Apply immediate fix (restart pod, rollback, etc.)
6. **Resolve** — Confirm service restored via smoke tests
7. **Post-mortem** — Complete within 48 hours of resolution

### Quick Commands

```bash
# Check pod status
kubectl get pods -n fintech

# Check pod logs
kubectl logs -f deployment/fintech-app -n fintech --tail=100

# Restart deployment
kubectl rollout restart deployment/fintech-app -n fintech

# Check rollout status
kubectl rollout status deployment/fintech-app -n fintech

# Check recent events
kubectl get events -n fintech --sort-by='.lastTimestamp'

# Describe a failing pod
kubectl describe pod <pod-name> -n fintech
```

---

## Deployment Procedures

### Standard Deployment (via ArgoCD GitOps)

1. Merge PR to `main` branch
2. GitHub Actions builds and pushes Docker image
3. Pipeline updates `values.yaml` with new image tag
4. ArgoCD auto-syncs and deploys to production
5. Monitor Grafana dashboard for 15 minutes post-deploy

### Manual Deployment (emergency only)

```bash
# Set context
aws eks update-kubeconfig --name fintech-eks-cluster --region us-east-1

# Deploy specific image tag
helm upgrade fintech-app ./kubernetes/helm/fintech-app \
  --namespace fintech \
  --set image.tag=<TAG> \
  --atomic --timeout 10m --wait
```

---

## Rollback Procedures

### Helm Rollback

```bash
# List release history
helm history fintech-app -n fintech

# Rollback to previous release
helm rollback fintech-app -n fintech

# Rollback to specific revision
helm rollback fintech-app 3 -n fintech
```

### ArgoCD Rollback

```bash
# Via CLI
argocd app rollback fintech-app --revision <REVISION>

# Or via ArgoCD UI → Application → History → Rollback
```

---

## Scaling Operations

### Manual HPA Override

```bash
# Scale up immediately (bypass HPA)
kubectl scale deployment fintech-app --replicas=10 -n fintech

# Check HPA status
kubectl get hpa -n fintech
```

### Cluster Autoscaler (EKS)

```bash
# Check current node count
kubectl get nodes

# View autoscaler logs
kubectl logs -n kube-system -l app=cluster-autoscaler
```

---

## SLI/SLO Definitions

### Availability SLO — 99.9% (monthly)

```
SLI = (successful_requests / total_requests) * 100
SLO = 99.9%
Error Budget = 0.1% = ~43.8 minutes/month
```

### Latency SLO — p95 < 500ms

```
SLI = http_request_duration_seconds{quantile="0.95"}
SLO = < 500ms
```

### Error Rate SLO — < 0.1%

```
SLI = rate(http_requests_total{status=~"5.."}[5m]) / rate(http_requests_total[5m])
SLO = < 0.1%
```

---

## Contacts

| Role | Name | Contact |
|------|------|---------|
| Platform Lead | — | #platform-eng |
| On-Call Rotation | — | PagerDuty |
| Security Team | — | #security |
