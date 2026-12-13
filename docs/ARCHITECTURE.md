# Architecture

This document explains **what every piece does and why it exists**. If you can
explain this page, you can explain the project.

---

## 1. Big picture

MatchPulse is intentionally a small application. The interesting part is how it
is packaged, deployed, scaled, and operated.

```mermaid
flowchart TB
    subgraph Internet
        User[Browser]
    end

    subgraph AWS["AWS account / VPC 10.0.0.0/16"]
        subgraph Public["Public subnets"]
            ALB[Application Load Balancer]
            NAT[NAT Gateway]
        end

        subgraph Private["Private subnets"]
            subgraph EKS["EKS worker nodes (managed node group)"]
                FE1[frontend pod<br/>nginx]
                FE2[frontend pod<br/>nginx]
                BE1[backend pod<br/>Express]
                BE2[backend pod<br/>Express]
                HPA[metrics-server + HPA]
            end
            RDS[(RDS PostgreSQL<br/>private, encrypted)]
        end

        ECR[(ECR<br/>backend + frontend images)]
        CW[CloudWatch<br/>logs + metrics]
    end

    User -->|HTTP| ALB
    ALB --> FE1
    ALB --> FE2
    FE1 -->|/api/*| BE1
    FE2 -->|/api/*| BE2
    BE1 -->|5432| RDS
    BE2 -->|5432| RDS
    HPA -. scales .-> BE1
    HPA -. scales .-> BE2
    ECR -. pulls .-> FE1
    ECR -. pulls .-> BE1
    FE1 -. logs/metrics .-> CW
    BE1 -. logs/metrics .-> CW
    Private --> NAT
```

The same request, in words:

1. Browser → **ALB** (created from the Kubernetes Ingress).
2. ALB → **frontend Service** → one of the nginx pods.
3. nginx returns the React app, and forwards `/api/*` to the internal
   **backend Service**.
4. Backend → **RDS PostgreSQL** over the private subnet.
5. **HPA** watches CPU; **CloudWatch** receives logs and metrics.
6. **ECR** is where the images came from; **GitHub Actions** put them there.

---

## 2. Components and responsibilities

### Frontend (`frontend/`)

- Vite builds React + TypeScript into static files (`dist/`).
- The Docker runtime uses `nginxinc/nginx-unprivileged`, which runs as UID 101
  and listens on port 8080 (no root, no privileged port).
- `nginx/default.conf` does three jobs:
  1. serve static files with an SPA fallback (`try_files ... /index.html`),
  2. answer `/healthz` for Kubernetes probes,
  3. proxy `/api/*` to `http://backend:8080` (Kubernetes Service DNS).

**Why proxy through nginx?** The browser only ever talks to one public Service.
The backend can stay ClusterIP and there is no CORS problem, because the browser
sees the API as same-origin.

### Backend (`backend/`)

- Express app with a small, explicit route list:
  - `GET /healthz` — liveness (process is alive).
  - `GET /readyz` — readiness (database is reachable).
  - `GET /api/pulses` — recent pulses.
  - `POST /api/pulses` — create a pulse (validated).
  - `GET /api/stats` — count, uptime, version.
  - `GET /api/compute` — CPU-bound demo endpoint for autoscaling.
- `db.ts` opens a `pg` connection pool, retries schema creation at startup, and
  exposes `checkDb()` for readiness.
- Logs are single-line JSON so CloudWatch can parse them.
- On `SIGTERM` the server stops accepting requests, closes the pool, and exits.
  This makes rolling updates and pod termination graceful.

**Why retry the database?** RDS can take a minute or two to become reachable
right after `terraform apply`. Crashing the pod on the first failure would cause
a restart loop; retrying is a realistic, simple reliability measure.

### Database (RDS PostgreSQL)

One table:

```sql
pulses (
  id         SERIAL PRIMARY KEY,
  author     VARCHAR(60)  NOT NULL,
  message    VARCHAR(280) NOT NULL,
  created_at TIMESTAMPTZ  NOT NULL DEFAULT NOW()
)
```

- The table is created idempotently (`CREATE TABLE IF NOT EXISTS`) on startup.
- This avoids a separate migration tool in a learning project, while keeping the
  schema visible in code. A real product would use versioned migrations.
- RDS is **private** and encrypted at rest. Its security group accepts port 5432
  only from the EKS node security group.

### Containers (Docker)

Both services use multi-stage builds:

- **Build stage** installs dependencies and compiles.
- **Runtime stage** copies only production artifacts.
- Backend runtime: `node:22-alpine`, user `node` (UID 1000), port 8080.
- Frontend runtime: unprivileged nginx, UID 101, port 8080.
- `.dockerignore` keeps `node_modules`, `.env`, and build output out of the
  build context.

### Registry (ECR)

- Two repositories: `matchpulse-backend` and `matchpulse-frontend`.
- Scan-on-push is enabled; a lifecycle policy keeps the 10 newest images.
- CI pushes immutable commit-SHA tags (e.g. `:a1b2c3d`). `latest` is only used
  for convenient manual demos.

### Orchestration (EKS)

- Managed control plane, one managed node group (2 × `t3.small`, max 3).
- Nodes live in **private** subnets; the control plane API endpoint is public
  (restrict its CIDR to your IP in `terraform.tfvars`).
- Core add-ons: VPC CNI, CoreDNS, kube-proxy. Terraform also installs the
  CloudWatch observability add-on.
- Cluster add-ons installed by `scripts/install-addons.sh`:
  - **AWS Load Balancer Controller** (Ingress → ALB)
  - **metrics-server** (CPU metrics for the HPA)

### Ingress and Services

- `frontend` — `ClusterIP`, port 8080.
- `backend` — `ClusterIP`, port 8080 (internal only).
- `Ingress` — class `alb`, annotation `target-type: ip`, routes `/` to the
  frontend Service. The controller creates the ALB, target groups, listeners,
  and security groups.

### Autoscaling

- Backend HPA: min 2, max 6, target 60% CPU utilization.
- CPU utilization is relative to the container **request** (`100m`), not its
  limit. If average CPU passes 60m per pod, the HPA adds replicas.
- Frontend HPA: min 2, max 4, target 70% CPU.
- `behavior` settings slow down scale-down (60s stabilization) to avoid flapping.

### CI/CD (GitHub Actions)

- `ci.yml`: tests/builds/manifests/Terraform validation on PRs.
- `deploy.yml`: on `main`, tests → build/push SHA-tagged images → `kubectl
  apply` → `kubectl set image` → `rollout status` → rollback on failure.
- Authentication: GitHub OIDC → `sts:AssumeRoleWithWebIdentity` →
  `matchpulse-github-deploy` role. No AWS keys in GitHub.
- EKS authorizes that role through an **EKS access entry**.

### Observability (CloudWatch)

- The `amazon-cloudwatch-observability` add-on runs the CloudWatch agent and
  Fluent Bit.
- Container logs go to `/aws/containerinsights/<cluster>/application`.
- Container Insights provides CPU, memory, pod count, and node metrics.
- Terraform creates an IRSA role and attaches `CloudWatchAgentServerPolicy`.

### Infrastructure (Terraform)

| File | Resources |
|---|---|
| `vpc.tf` | VPC, 2 public + 2 private subnets, single NAT gateway, ELB tags |
| `eks.tf` | EKS cluster, managed node group, core add-ons |
| `rds.tf` | DB subnet group, security group, PostgreSQL instance, random password |
| `ecr.tf` | Two repositories, scan-on-push, lifecycle policy |
| `github_oidc.tf` | OIDC provider, deploy role, EKS access entry, ALB controller IRSA |
| `observability.tf` | CloudWatch add-on + IRSA role |
| `outputs.tf` | Values consumed by scripts and GitHub variables |

---

## 3. Why each AWS service?

| Service | Problem it solves | Alternative we avoided |
|---|---|---|
| EKS | Managed Kubernetes control plane; learns real K8s without operating etcd | Self-managed Kubernetes (too much ops) |
| ECR | Private, IAM-integrated image registry near EKS | Docker Hub (rate limits, public by default) |
| RDS | Managed PostgreSQL backups/patching, private networking | PostgreSQL pod in the cluster (stateful ops burden) |
| ALB Controller | Turns an Ingress into a real AWS ALB with health checks | NodePort (awkward, exposes node ports) |
| CloudWatch | Managed logs/metrics, no extra observability stack | Prometheus + Grafana (more moving parts) |
| Terraform | Reproducible, reviewable infrastructure | Manual console clicks (not reproducible) |

---

## 4. Security model

Layers, from outside in:

1. **ALB** is the only public entry point. Port 80 only in this demo.
2. **Backend** has no public Service and no Ingress route.
3. **RDS** has `publicly_accessible = false`; security group restricted to the
   EKS node security group.
4. **Pods** run as non-root with `allowPrivilegeEscalation: false` and all Linux
   capabilities dropped. The backend also uses a read-only root filesystem.
5. **Secrets** are stored in a Kubernetes Secret created from Terraform outputs.
   The repository contains only an example file.
6. **CI identity** is short-lived (OIDC). The trust policy only allows the
   `main` branch of the configured repository.
7. **ECR** scans images on push.

See [`../docs/DEPLOYMENT.md`](DEPLOYMENT.md) for the exact IAM permissions.

---

## 5. Deployment lifecycle

```text
git push main
   │
   ├─ CI: test + build
   ├─ OIDC assume role
   ├─ docker build/push :SHA ──► ECR
   ├─ kubectl apply -f k8s/
   ├─ kubectl set image deployment/backend  ...:SHA
   ├─ kubectl set image deployment/frontend ...:SHA
   ├─ new ReplicaSet created (maxSurge 1, maxUnavailable 0)
   ├─ readiness probe /readyz must pass
   ├─ old pods terminated one by one
   └─ kubectl rollout status succeeds
```

If `rollout status` times out or fails, the workflow runs `rollout undo` and
prints events, deployment description, and backend logs.

---

## 6. Deliberate simplifications

These are **on purpose** to keep the project learnable. They are also good
answers to "what would you improve?" in a viva.

| Simplification | Production improvement |
|---|---|
| Schema created in application startup | Versioned migrations (e.g. Flyway, Liquibase, `node-pg-migrate`) |
| Single RDS instance, single NAT gateway | Multi-AZ RDS, NAT per AZ |
| Public EKS API endpoint | Private endpoint + VPN/SSM access |
| CI deploy role has cluster-admin | Namespace-scoped RBAC for the deploy role |
| HTTP only | ACM certificate + HTTPS listener + redirect |
| No WAF/rate limiting | AWS WAF on the ALB, backend rate limiting |
| Local Terraform state | S3 backend with encryption + DynamoDB lock |
| No image digest pinning | Deploy by digest, require signed images |
| `latest` tag exists for manual demos | Immutable tags only |

---

## 7. What a teacher is likely to ask

The full Q&A is in [`TEACHER_GUIDE.md`](TEACHER_GUIDE.md). Short version:

- **Why Kubernetes?** It gives declarative deployments, self-healing, rolling
  updates, service discovery, and autoscaling without custom scripts.
- **Why not just EC2 + Docker?** That works for one container, but you rebuild
  health checks, restarts, scaling, and zero-downtime deploys yourself.
- **Why RDS instead of a database pod?** Persistent state is the risky part;
  managed backups, patching, and failover are worth it.
- **How does the HPA know CPU?** `metrics-server` reads kubelet metrics; the HPA
  compares average usage to the pod's CPU request.
- **How does OIDC work?** GitHub signs a short-lived token; AWS STS trusts the
  token for a specific repo/branch and returns temporary credentials.
- **What did you actually run?** The local stack and all builds/tests were
  executed; AWS resources require your own account and are created by
  `terraform apply`. Evidence is in [`EVIDENCE.md`](EVIDENCE.md).
