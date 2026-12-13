# MatchPulse — Cloud-Native Microservices on AWS EKS

MatchPulse is a small full-stack application used to demonstrate a realistic,
production-inspired deployment on AWS:

- **React + TypeScript** frontend served by nginx
- **Node.js + Express + TypeScript** REST API
- **Amazon RDS PostgreSQL** for persistent storage
- **Docker** images stored in **Amazon ECR**
- **Amazon EKS** for orchestration, with the **AWS Load Balancer Controller**
- **Horizontal Pod Autoscaling** using `metrics-server`
- **GitHub Actions** CI/CD with **AWS OIDC** (no long-lived AWS keys)
- **Amazon CloudWatch** for logs and container metrics
- **Terraform** for reproducible AWS infrastructure

The goal is not to hide Kubernetes behind abstractions. Every moving part is
small enough to read, run, and explain to another engineer or a teacher.

> **New here?** Read [`docs/TEACHER_GUIDE.md`](docs/TEACHER_GUIDE.md) for a
> 10-minute walkthrough and viva-style Q&A, then
> [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for the design details.

---

## Architecture

```mermaid
flowchart LR
    B[Browser] -->|HTTP :80| ALB[Application Load Balancer]
    ALB -->|/| FE[frontend pods<br/>nginx + React build<br/>2-4 replicas]
    FE -->|/api/* internal ClusterIP| BE[backend pods<br/>Express API<br/>2-6 replicas]
    BE -->|TCP 5432 private| DB[(Amazon RDS<br/>PostgreSQL)]

    ECR[(Amazon ECR)] -. image pull .-> FE
    ECR -. image pull .-> BE

    GH[GitHub Actions] -->|OIDC temporary creds| IAM[AWS IAM role]
    GH -->|docker push| ECR
    GH -->|kubectl apply + rollout| EKS[EKS control plane]

    HPA[metrics-server + HPA] -. CPU-based scaling .-> BE
    BE -. logs + metrics .-> CW[CloudWatch]
    FE -. logs + metrics .-> CW
```

**Request flow**

1. A user opens the ALB DNS name created by the Ingress.
2. The ALB forwards the request to the `frontend` Service (pods run nginx).
3. nginx serves the React bundle. For `/api/*`, nginx proxies to the internal
   `backend` Service, so the backend is never exposed publicly.
4. The backend reads and writes pulses in the private RDS database.
5. `metrics-server` feeds CPU usage to the HPA, which adds or removes backend
   pods. CloudWatch receives container logs and metrics.

See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for the component-by-component explanation.

---

## Technology stack

| Layer | Technology | Why |
|---|---|---|
| Frontend | React 18, TypeScript, Vite | Fast builds, small static bundle, typed UI |
| Web server | nginx (unprivileged image) | Serves static files and proxies the API |
| Backend | Node.js 22, Express, TypeScript | Simple, familiar REST API |
| Database | PostgreSQL 16 on Amazon RDS | Managed backups/patching, private by default |
| Containers | Docker multi-stage builds | Small images, non-root users |
| Registry | Amazon ECR | Private images close to EKS |
| Orchestration | Amazon EKS | Managed Kubernetes control plane |
| Ingress | AWS Load Balancer Controller | Creates an ALB from a Kubernetes Ingress |
| Autoscaling | HPA v2 + metrics-server | CPU-based horizontal scaling |
| CI/CD | GitHub Actions + AWS OIDC | Keyless, automated build and deploy |
| Observability | CloudWatch Container Insights | Logs, CPU/memory, pod health |
| Infrastructure | Terraform | Reproducible VPC, EKS, RDS, ECR, IAM |

---

## Repository structure

```text
pulse/
├── backend/                 Express + TypeScript API
│   ├── src/
│   │   ├── app.ts           Express app, middleware, routes
│   │   ├── index.ts         Startup, DB retry, graceful shutdown
│   │   ├── db.ts            PostgreSQL pool + schema bootstrap
│   │   ├── config.ts        Environment variable loading
│   │   ├── logger.ts        JSON logs (CloudWatch friendly)
│   │   ├── lib/             Pure validation + CPU-demo helpers
│   │   └── routes/          health, readiness, pulses, stats, compute
│   └── Dockerfile           Multi-stage, non-root runtime
├── frontend/                React + TypeScript UI
│   ├── src/                 App, components, API client, styles
│   ├── nginx/default.conf   Static hosting + /api proxy + /healthz
│   └── Dockerfile           Build stage + unprivileged nginx
├── k8s/                     Kubernetes manifests
│   ├── namespace.yaml
│   ├── configmap.yaml       Non-sensitive backend configuration
│   ├── *-deployment.yaml    Rolling updates, probes, resources, security
│   ├── *-service.yaml       ClusterIP internal services
│   ├── ingress.yaml         ALB annotations
│   ├── *-hpa.yaml           Autoscaling policies
│   ├── *-pdb.yaml           Disruption budgets
│   └── examples/            Secret shape (never a real credential)
├── infra/terraform/         VPC, EKS, RDS, ECR, IAM/OIDC, CloudWatch
├── .github/workflows/       ci.yml (safe) and deploy.yml (main branch)
├── loadtest/                k6 load test for the autoscaling demo
├── scripts/                 Operational helper scripts
├── docs/                    Architecture, deployment, operations, teaching
├── docker-compose.yml       Local PostgreSQL + backend + frontend
└── Makefile                 Discoverable command shortcuts
```

---

## Quick start (local, no AWS)

Prerequisites: Docker with Compose.

```bash
docker compose up --build -d
curl -s localhost:8080/healthz      # {"status":"ok"}
curl -s localhost:8080/readyz       # {"status":"ready","database":"up"}
open http://localhost:3000          # Linux: xdg-open http://localhost:3000
```

Send a pulse:

```bash
curl -s -X POST localhost:8080/api/pulses \
  -H 'Content-Type: application/json' \
  -d '{"author":"Ada","message":"Hello from MatchPulse"}'
```

Stop everything:

```bash
docker compose down -v
```

For running the backend and frontend directly with hot reload, see
[`docs/LOCAL_DEVELOPMENT.md`](docs/LOCAL_DEVELOPMENT.md).

---

## Deploy to AWS (short version)

Prerequisites: AWS CLI (authenticated), Terraform ≥ 1.6, kubectl, Helm, Docker, k6 (optional).

```bash
# 1. Create the infrastructure (VPC, EKS, RDS, ECR, IAM, CloudWatch add-on)
cd infra/terraform
cp terraform.tfvars.example terraform.tfvars
#    edit: github_repository = "your-user/pulse"
#          cluster_endpoint_public_access_cidrs = ["YOUR_IP/32"]
terraform init
terraform apply

# 2. Point kubectl at the cluster and install cluster add-ons
cd ../..
make kubeconfig
make addons

# 3. Build/push images and deploy
make image-push TAG=v1
make deploy TAG=v1

# 4. Get the public URL and verify
make verify
```

Full instructions, including GitHub OIDC setup and troubleshooting:
[`docs/DEPLOYMENT.md`](docs/DEPLOYMENT.md).

> **Cost warning:** EKS, NAT Gateway, RDS and the ALB are not free-tier
> resources. Expect roughly `$0.20–0.30/hour` while the environment is running.
> Run `make destroy` as soon as the demo is over.

---

## CI/CD

- **`ci.yml`** runs on pull requests and feature branches: backend type check,
  unit tests, build; frontend build; Docker builds; `terraform validate`.
- **`deploy.yml`** runs on pushes to `main`:
  1. runs the same tests,
  2. assumes an AWS IAM role through GitHub OIDC,
  3. builds and pushes `${GITHUB_SHA::7}` tagged images to ECR,
  4. applies the Kubernetes manifests,
  5. updates the Deployments with `kubectl set image`,
  6. waits for `kubectl rollout status`,
  7. if the rollout fails, automatically runs `kubectl rollout undo` and prints
     diagnostics.

Required GitHub repository **variables** (not secrets):

| Variable | Value |
|---|---|
| `AWS_DEPLOY_ROLE_ARN` | `terraform output -raw github_deploy_role_arn` |
| `AWS_REGION` | e.g. `us-east-1` |
| `EKS_CLUSTER_NAME` | `terraform output -raw cluster_name` |

No AWS access keys are stored in GitHub.

---

## Demonstrations

### Autoscaling

```bash
kubectl get hpa backend -n matchpulse -w
make loadtest              # k6 ramps to 80 virtual users
```

The backend HPA scales between 2 and 6 replicas at 60% average CPU. The load test
also samples the HPA every 10 seconds so the before/after output can be attached
as evidence. Details: [`docs/OPERATIONS.md`](docs/OPERATIONS.md#autoscaling-demonstration).

### Rolling update and rollback

```bash
kubectl -n matchpulse rollout history deployment/backend
kubectl -n matchpulse rollout undo deployment/backend   # or: make rollback
```

The deployments use `maxUnavailable: 0` and readiness probes, so a new pod must
be ready before an old one is removed. A failed rollout is automatically rolled
back by CI. Details: [`docs/OPERATIONS.md`](docs/OPERATIONS.md#rollout-and-rollback).

### Monitoring and debugging

```bash
kubectl -n matchpulse get pods,hpa,ingress
kubectl -n matchpulse describe pod <pod>
kubectl -n matchpulse logs deploy/backend --tail=100
kubectl -n matchpulse get events --sort-by=.lastTimestamp
aws logs tail /aws/containerinsights/matchpulse/application --follow
```

Command cheat-sheet: [`docs/OPERATIONS.md`](docs/OPERATIONS.md#debugging-cheat-sheet).

---

## Security decisions

- RDS is **private** (no public endpoint) and only accepts traffic from the EKS
  node security group.
- The backend Service is **ClusterIP only**; users reach the backend only
  through nginx on the frontend pods.
- Containers run as **non-root** with dropped Linux capabilities.
- The database password is generated by Terraform and written **directly into a
  Kubernetes Secret** by a script. It is never committed.
- GitHub Actions uses **OIDC short-lived credentials**, with the trust policy
  restricted to the configured repository and the `main` branch.
- ECR image scanning is enabled on push.

Production improvements that were intentionally left out of this learning
project are listed in [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md#deliberate-simplifications).

---

## Evidence

Real local build/run outputs are recorded in [`docs/EVIDENCE.md`](docs/EVIDENCE.md).
That document also contains the exact commands and a checklist for capturing the
AWS results (ALB URL, HPA scaling, rollout, rollback, CloudWatch logs) after you
deploy with your own account.

---

## Documentation map

| Document | Contents |
|---|---|
| [`docs/PROJECT_EXPLANATION.md`](docs/PROJECT_EXPLANATION.md) | Plain-language "what this is and how it works" walkthrough for a presentation |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | Diagrams, request flow, design decisions, trade-offs |
| [`docs/DEPLOYMENT.md`](docs/DEPLOYMENT.md) | Step-by-step AWS and GitHub setup, teardown |
| [`docs/OPERATIONS.md`](docs/OPERATIONS.md) | Autoscaling, rollout/rollback, monitoring, debugging |
| [`docs/ROLLOUT_DEMO.md`](docs/ROLLOUT_DEMO.md) | Local kind-based rollout/rollback demo (no AWS cost) |
| [`docs/LOCAL_DEVELOPMENT.md`](docs/LOCAL_DEVELOPMENT.md) | Run without Docker, API examples, database access |
| [`docs/TEACHER_GUIDE.md`](docs/TEACHER_GUIDE.md) | 10-minute demo, explanation script, viva Q&A |
| [`docs/PHASES.md`](docs/PHASES.md) | The project phases, files, and verification commands |
| [`docs/EVIDENCE.md`](docs/EVIDENCE.md) | Actual local outputs + AWS evidence checklist |
| [`project.md`](project.md) | Original specification plus implementation notes |
