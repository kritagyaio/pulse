# Project phases and verification

This maps the original specification (`project.md`) to what is in the repository.
For each phase: **what**, **why**, **files**, **how to verify**, **status**.

Status legend:

- ✅ done and executed locally
- 🟡 implemented/validated, needs an AWS account to execute
- ⏳ requires your AWS/GitHub account and a live deployment

> **Deviation from the original spec:** the starting repository was empty (only
> `project.md`), so Phase 1's "existing MatchPulse application" did not exist.
> The application was built as a minimal but complete base (Phase 0). The
> original intent — make the infrastructure and deployment the focus — is
> preserved.

---

## Phase 0/1 — Understand and prepare the application

**What:** A small full-stack app with a clear separation between frontend,
backend, and database.

**Why:** You cannot deploy what you cannot run. The app is intentionally simple
so the infrastructure remains the interesting part.

**Files:**

- `backend/` — Express API, PostgreSQL pool, validation, JSON logging, graceful
  shutdown, health/readiness.
- `frontend/` — React UI, API client, nginx config.
- `docker-compose.yml` — local PostgreSQL + services.

**Verify:**

```bash
cd backend && npm install && npm run typecheck && npm test && npm run build
cd ../frontend && npm install && npm run build
cd .. && docker compose up --build -d && docker compose ps
curl -s localhost:8080/readyz
curl -s localhost:3000/api/stats
docker compose down -v
```

**Status:** ✅

---

## Phase 2 — Dockerfiles and local container execution

**What:** Multi-stage, non-root images for both services, with `.dockerignore`,
health checks, and explicit ports.

**Why:** Containers must be reproducible and small before they reach a registry.
Running as non-root reduces the impact of a container compromise.

**Files:**

- `backend/Dockerfile` — deps → build → runtime; user `node` (UID 1000).
- `frontend/Dockerfile` — build → `nginxinc/nginx-unprivileged` (UID 101).
- `backend/.dockerignore`, `frontend/.dockerignore`.
- `frontend/nginx/default.conf`.

**Verify:**

```bash
docker compose up --build -d
docker images | grep matchpulse
docker compose exec backend id          # uid=1000(node)
docker compose ps                       # all healthy
docker compose down -v
```

**Status:** ✅ (backend 171MB, frontend 48.4MB in this environment)

---

## Phase 3 — AWS ECR and EKS infrastructure

**What:** Terraform creates the VPC, EKS cluster, managed node group, private
RDS, two ECR repositories, IAM roles, GitHub OIDC provider, ALB controller IRSA,
and the CloudWatch add-on.

**Why:** Reproducible infrastructure beats undocumented console clicks. RDS is
private; the only public entry point is the ALB.

**Files:**

- `infra/terraform/*.tf`
- `infra/terraform/terraform.tfvars.example`
- `scripts/kubeconfig.sh`, `scripts/install-addons.sh`

**Verify:**

```bash
cd infra/terraform
terraform init
terraform fmt -check -recursive
terraform validate
# with AWS credentials:
terraform apply
terraform output
cd ../..
make kubeconfig
make addons
kubectl get nodes
kubectl -n kube-system get pods | grep -E 'load-balancer|metrics-server'
```

**Status:** 🟡 (config validated; apply requires AWS)

---

## Phase 4 — Kubernetes deployment

**What:** Namespace, ConfigMap, Secret, Deployments, Services, resource
requests/limits, readiness/liveness probes, rolling update strategy, PDBs.

**Why:** Kubernetes should manage desired state, health, and zero-downtime
rollouts, not shell scripts.

**Files:**

- `k8s/namespace.yaml`
- `k8s/configmap.yaml`
- `k8s/backend-deployment.yaml`, `k8s/frontend-deployment.yaml`
- `k8s/backend-service.yaml`, `k8s/frontend-service.yaml`
- `k8s/backend-pdb.yaml`, `k8s/frontend-pdb.yaml`
- `scripts/create-secret.sh`
- `scripts/build-push.sh`, `scripts/deploy.sh`

**Verify:**

```bash
make secret
make image-push TAG=v1
make deploy TAG=v1
kubectl -n matchpulse get pods -o wide
kubectl -n matchpulse get deploy,svc,configmap,secret
kubectl -n matchpulse rollout status deploy/backend
```

**Status:** 🟡 (manifests validated; deployment requires AWS)

---

## Phase 5 — Ingress, health checks, autoscaling

**What:** ALB Ingress, backend/frontend HPAs, metrics-server, k6 load test, HPA
sampling script.

**Why:** Prove that the platform reacts to real traffic instead of showing fake
screenshots.

**Files:**

- `k8s/ingress.yaml`
- `k8s/backend-hpa.yaml`, `k8s/frontend-hpa.yaml`
- `loadtest/loadtest.js`, `loadtest/README.md`
- `scripts/loadtest.sh`

**Verify:**

```bash
kubectl -n matchpulse get ingress
kubectl -n matchpulse get hpa
make loadtest
kubectl -n matchpulse get hpa backend
```

**Status:** 🟡 (config complete; live scaling requires AWS)

---

## Phase 6 — GitHub Actions CI/CD

**What:** PR workflow for safe checks; main-branch workflow for OIDC auth, ECR
push, EKS deploy, rollout verification, and automatic rollback.

**Why:** Deployments should be repeatable, observable, and keyless. A failed
rollout should recover automatically and leave diagnostics.

**Files:**

- `.github/workflows/ci.yml`
- `.github/workflows/deploy.yml`
- `infra/terraform/github_oidc.tf`

**Verify:**

- Open a PR → the `CI` workflow runs.
- Push to `main` → the `Deploy to EKS` workflow runs.
- Confirm no AWS keys exist under repository secrets.
- Confirm images in ECR are tagged with the commit SHA.

**Status:** 🟡/⏳ (workflows present; live run requires a GitHub repo with AWS
variables)

---

## Phase 7 — Monitoring, failure recovery, rollback

**What:** CloudWatch Container Insights + Fluent Bit logs; runbooks for probing
failures, bad images, rollbacks, and self-healing.

**Why:** A deployment is not finished until you can see what it is doing and
recover when it breaks.

**Files:**

- `infra/terraform/observability.tf`
- `docs/OPERATIONS.md`
- `scripts/rollback.sh`
- Deploy workflow rollback step

**Verify:**

```bash
aws logs tail /aws/containerinsights/matchpulse/application --since 10m
kubectl -n matchpulse logs deploy/backend --tail=50
kubectl -n matchpulse get events --sort-by=.lastTimestamp
make rollback
kubectl -n matchpulse rollout history deploy/backend
```

**Status:** 🟡/⏳ (configured; live evidence requires AWS)

---

## Phase 8 — Documentation and validation

**What:** README, architecture, deployment, operations, local development,
teacher guide, evidence, and this phase mapping.

**Why:** The project should be understandable without the original author
present, and every claim should be backed by a command.

**Files:**

- `README.md`
- `docs/ARCHITECTURE.md`
- `docs/DEPLOYMENT.md`
- `docs/OPERATIONS.md`
- `docs/LOCAL_DEVELOPMENT.md`
- `docs/TEACHER_GUIDE.md`
- `docs/EVIDENCE.md`
- `docs/PHASES.md`

**Verify:**

```bash
make help
make test
make build
(cd infra/terraform && terraform validate)
```

**Status:** ✅ (local); AWS evidence checklist in `docs/EVIDENCE.md`

---

## Remaining work for a fully live demonstration

1. Run `terraform apply` in your AWS account.
2. Set the three GitHub repository variables.
3. Push to `main` and watch the deploy workflow.
4. Capture the outputs listed in `docs/EVIDENCE.md` (ALB, HPA, rollout,
   rollback, CloudWatch).
5. Run `make destroy` when finished.

Do not claim these steps are complete until you have the real output.
