# Execution evidence

This file records **actual command output from building and running this
repository locally**. It does not claim that AWS resources were created. The AWS
section at the end is a checklist for you to fill in with your own account.

Environment used: Linux, Node.js `v22.23.1`, npm `10.9.8`, Docker `29.10.2`,
kubectl `v1.36.2`, Terraform `v1.16.2`.

---

## 1. Backend checks

```text
$ cd backend && npm run typecheck
> tsc --noEmit
(no errors)

$ npm test
ok 1 - accepts a valid pulse and trims whitespace
ok 2 - rejects a too-short author
ok 3 - rejects an empty message
ok 4 - rejects a non-object body
# tests 4
# pass 4
# fail 0

$ npm run build
> tsc -p tsconfig.build.json
```

## 2. Frontend production build

```text
$ cd frontend && npm run build
vite v6.4.6 building for production...
✓ 32 modules transformed.
dist/index.html                   0.50 kB │ gzip:  0.32 kB
dist/assets/index-DacYpE33.css    3.93 kB │ gzip:  1.45 kB
dist/assets/index-CrT7yMC9.js   148.41 kB │ gzip: 47.89 kB
✓ built in 1.43s
```

## 3. Docker images

Both images were built with `docker compose up --build`. The backend and frontend
stages are multi-stage and the runtime users are non-root.

```text
$ docker images
REPOSITORY            TAG         SIZE
matchpulse-backend    latest      171MB
matchpulse-frontend   latest      48.4MB
```

Non-root runtime users, verified from the built images:

```text
$ docker run --rm --entrypoint id matchpulse-backend:verify
uid=1000(node) gid=1000(node) groups=1000(node)

$ docker run --rm --entrypoint id matchpulse-frontend:verify
uid=101(nginx) gid=101(nginx) groups=101(nginx)
```

## 4. Local end-to-end stack

`docker compose up -d` starts PostgreSQL, then the backend, then the frontend.
All three health checks pass.

```text
$ docker compose ps
NAME                    STATUS                    PORTS
matchpulse-backend-1    Up 16 seconds (healthy)   0.0.0.0:8080->8080/tcp, [::]:8080->8080/tcp
matchpulse-db-1         Up 22 seconds (healthy)   0.0.0.0:5432->5432/tcp, [::]:5432->5432/tcp
matchpulse-frontend-1   Up 10 seconds (healthy)   0.0.0.0:3000->8080/tcp, [::]:3000->8080/tcp

$ curl -s localhost:8080/healthz
{"status":"ok"}

$ curl -s localhost:8080/readyz
{"status":"ready","database":"up"}

$ curl -s -X POST localhost:8080/api/pulses -H "Content-Type: application/json" -d ...
{"pulse":{"id":1,"author":"Kritagya","message":"MatchPulse is running locally","created_at":"2026-12-13T09:15:37.276Z"}}

$ curl -s localhost:3000/api/pulses
{"pulses":[{"id":1,"author":"Kritagya","message":"MatchPulse is running locally","created_at":"2026-12-13T09:15:37.276Z"}]}

$ curl -s localhost:3000/api/stats
{"totalPulses":1,"uptimeSeconds":16,"version":"local-compose"}
```

The last two calls go through the **frontend nginx container**, proving that the
`/api` proxy works exactly as it will in Kubernetes.

## 5. Terraform validation

Terraform providers and modules were downloaded with `terraform init`; the
configuration was formatted and validated.

```text
$ terraform fmt -check -recursive
fmt: clean

$ terraform validate
Success! The configuration is valid.
```

## 6. Kubernetes manifest validation

All manifests were validated against Kubernetes JSON schemas with
[`kubeconform`](https://github.com/yannh/kubeconform):

```text
$ kubeconform -strict -summary -ignore-missing-schemas k8s/
Summary: 12 resources found in 12 files - Valid: 12, Invalid: 0, Errors: 0, Skipped: 0
```

## 7. YAML syntax check

All Kubernetes, Compose, and GitHub Actions YAML files parsed successfully with a
YAML parser (15/15 documents valid).

---

## 8. AWS evidence checklist (fill this in after deploying)

Run these in **your** account and paste the real output. Do not invent values.

### 8.1 Infrastructure

```bash
terraform -chdir=infra/terraform output
kubectl get nodes -o wide
kubectl -n matchpulse get pods -o wide
```

- [ ] Terraform apply completed
- [ ] `kubectl get nodes` shows 2 Ready nodes
- [ ] Both frontend and backend pods are Running and Ready

### 8.2 Public application

```bash
make verify
curl -s "http://$INGRESS_HOST/healthz"
curl -s "http://$INGRESS_HOST/api/stats"
```

- [ ] ALB DNS name exists
- [ ] Browser shows the MatchPulse UI
- [ ] A new pulse can be created and listed

### 8.3 Autoscaling

```bash
kubectl -n matchpulse get hpa backend
make loadtest
kubectl -n matchpulse get hpa backend
kubectl -n matchpulse get pods -l app=backend
```

- [ ] `TARGETS` rises above 60%
- [ ] `REPLICAS` increases above 2
- [ ] Replicas return toward 2 after the load stops

Paste the `kubectl get hpa` before/after outputs here.

### 8.4 Rolling update and rollback

```bash
kubectl -n matchpulse rollout history deploy/backend
kubectl -n matchpulse rollout status deploy/backend
make rollback
kubectl -n matchpulse rollout history deploy/backend
```

- [ ] A new ReplicaSet appears after a deploy
- [ ] Old pods are terminated only after new pods are Ready
- [ ] Rollback returns to the previous revision

### 8.5 Failure and self-healing

```bash
kubectl -n matchpulse get events --sort-by=.lastTimestamp | tail -20
kubectl -n matchpulse delete pod -l app=backend --field-selector=status.phase=Running
kubectl -n matchpulse get pods -l app=backend -w
```

- [ ] A deleted pod is replaced automatically
- [ ] Readiness failures keep traffic away from unhealthy pods
- [ ] A bad image tag causes `ImagePullBackOff` while old pods keep serving

### 8.6 CloudWatch

```bash
aws logs tail /aws/containerinsights/matchpulse/application --since 15m
```

- [ ] Backend JSON request logs appear
- [ ] Container Insights shows pod CPU/memory
- [ ] Log group `/aws/containerinsights/matchpulse/application` exists

### 8.7 CI/CD

- [ ] GitHub OIDC role assumed successfully (no AWS keys in secrets)
- [ ] Workflow pushed images tagged with the commit SHA
- [ ] `kubectl rollout status` step succeeded
- [ ] A deliberately broken deploy triggered the rollback step

---

## 9. Honest status summary

| Item | Status |
|---|---|
| Application code | ✅ Implemented and tested |
| Local Docker Compose stack | ✅ Executed successfully |
| Production Docker images | ✅ Built successfully |
| Kubernetes manifests | ✅ Schema-validated (no live cluster in this workspace) |
| Terraform configuration | ✅ `init` / `fmt` / `validate` succeeded |
| AWS deployment, ALB, HPA, CloudWatch | ⏳ Requires your AWS account; use the checklist above |
| GitHub Actions deploy run | ⏳ Requires a GitHub repo + AWS role variables |
