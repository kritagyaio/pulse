# MatchPulse — quick explanation for the teacher

**One sentence:** MatchPulse is a small React + Node.js + PostgreSQL app used to
demonstrate a production-style cloud deployment: containers, Kubernetes on AWS,
Terraform, CI/CD, autoscaling, and observability.

The app is deliberately simple. The marks are in **how it is packaged, deployed,
scaled, secured, and operated**.

---

## 1. Complete end-to-end flow

### A. User flow: sending and reading a message

```mermaid
sequenceDiagram
    actor User
    participant Browser
    participant ALB
    participant nginx as Frontend nginx
    participant API as Backend Express
    participant DB as RDS PostgreSQL

    User->>Browser: Open MatchPulse
    Browser->>ALB: GET /
    ALB->>nginx: Route to frontend pod
    nginx-->>Browser: React app

    Browser->>ALB: GET /api/pulses + /api/stats
    ALB->>nginx: Route to frontend pod
    nginx->>API: Proxy /api/*
    API->>DB: SELECT pulses + COUNT
    DB-->>API: Rows
    API-->>nginx: JSON
    nginx-->>Browser: Feed + stats

    User->>Browser: Enter name + message, submit
    Browser->>ALB: POST /api/pulses
    ALB->>nginx: Route to frontend pod
    nginx->>API: Proxy /api/pulses
    API->>API: Validate (author 2-60, message 1-280)
    API->>DB: INSERT pulse
    DB-->>API: New row
    API-->>nginx: 201 JSON
    nginx-->>Browser: Success
    Browser->>ALB: Refresh feed + stats
```

In words:

1. Browser opens the ALB URL.
2. ALB sends the request to a frontend pod.
3. nginx serves the React app.
4. The browser requests `/api/pulses` and `/api/stats`.
5. nginx proxies those calls to the internal backend Service.
6. The backend reads PostgreSQL and returns JSON.
7. The user submits a name and message.
8. nginx proxies `POST /api/pulses`; the backend validates it and inserts a row.
9. The UI refreshes and shows the new pulse. It also polls every 10 seconds.

Only the frontend is public. The backend is `ClusterIP`-only, so the internet
cannot reach it directly.

### B. Internal flow: infrastructure and deployment

```mermaid
flowchart TB
    Dev[Developer] -->|git push main| GHA[GitHub Actions]
    TF[Terraform run locally] --> VPC[VPC + subnets]
    TF --> EKS[EKS cluster]
    TF --> RDS[(RDS PostgreSQL)]
    TF --> ECR[(ECR)]
    TF --> IAM[IAM / OIDC roles]

    GHA -->|1 test| Tests[CI checks]
    GHA -->|2 OIDC| IAM
    GHA -->|3 build + push SHA tag| ECR
    GHA -->|4 kubectl apply / set image| EKS
    EKS --> Pods[frontend + backend pods]
    ECR -->|pull images| Pods
    Pods -->|SQL| RDS
    Pods -.->|logs + metrics| CW[CloudWatch]
    Ingress[Ingress] --> Ctrl[ALB Controller]
    Ctrl -->|creates| ALB[ALB]
    ALB -->|HTTP| Pods
    HPA[HPA + metrics-server] -.->|scale| Pods
```

In words:

1. **You run Terraform locally.** It calls AWS APIs and creates the VPC, EKS,
   RDS, ECR, and IAM/OIDC roles. GitHub Actions does **not** create these.
2. Helm installs the ALB Controller and metrics-server. A script writes the RDS
   password into a Kubernetes Secret.
3. A developer pushes code to `main`.
4. GitHub Actions runs tests and builds the images.
5. GitHub assumes the AWS deploy role using **OIDC** — no stored keys.
6. Actions pushes SHA-tagged images to the existing ECR repositories.
7. Actions runs `kubectl apply` and `kubectl set image` against the existing EKS
   cluster.
8. EKS pulls the images from ECR and starts the frontend/backend pods.
9. The ALB Controller sees the Ingress and creates the ALB.
10. The HPA scales pods on CPU; CloudWatch receives logs and metrics.

### C. What creates what

| Thing | Created by |
|---|---|
| VPC, EKS, RDS, ECR, IAM roles | **Terraform** |
| Docker images | **GitHub Actions** |
| Kubernetes Deployments, Services, HPA | **GitHub Actions** (`kubectl apply`) |
| ALB | **AWS Load Balancer Controller** (triggered by the Ingress) |
| Pulses (user data) | **Backend** inserts them into **RDS** |

### D. Data flow

| Data | Path |
|---|---|
| New message | Browser → nginx → backend → RDS row |
| Feed and stats | RDS → backend → nginx → browser |
| Container image | Source → Actions build → ECR → EKS node → pod |
| Logs and metrics | Container stdout → CloudWatch |
| Infrastructure state | Terraform → AWS APIs → resources + Terraform state |

---

## 2. Main components

| Component | Role |
|---|---|
| **VPC** | 2 public subnets (ALB/NAT) + 2 private subnets (nodes/RDS) across 2 AZs |
| **EKS** | Managed Kubernetes control plane |
| **Node group** | 2 × `t3.small` EC2 workers (max 3) |
| **Deployment / ReplicaSet** | Runs pods, self-heals, keeps old versions for rollback |
| **Service** | Stable DNS/IP; backend is `ClusterIP`, so it is internal only |
| **Ingress + ALB** | Public HTTP entry point; ALB Controller creates the ALB |
| **ECR** | Private registry for versioned frontend/backend images |
| **RDS** | Private, encrypted PostgreSQL; data survives pod restarts |
| **IAM + OIDC** | GitHub assumes a role with short-lived credentials, no stored keys |
| **IRSA** | Pod-level AWS permissions for ALB Controller and CloudWatch |
| **HPA + metrics-server** | Scales backend pods on CPU (2–6 pods at 60%) |
| **PDB** | Keeps at least one backend pod available during drains |
| **CloudWatch** | Container logs and metrics |

---

## 3. How the application works

- **Frontend:** React + TypeScript built by Vite; served by unprivileged nginx
  (UID 101, port 8080). nginx serves the SPA, answers `/healthz`, and proxies
  `/api/*` to `http://backend:8080`.
- **Backend:** Node.js 22 + Express. Routes: `/healthz`, `/readyz`,
  `/api/pulses`, `/api/stats`, `/api/compute`.
- **Database:** PostgreSQL 16, one `pulses` table created idempotently at startup.
- **Reliability:** connection pool + DB retry at startup; graceful shutdown on
  `SIGTERM`; JSON logs for CloudWatch.
- **Local run:** Docker Compose runs PostgreSQL, backend, and frontend together.

---

## 4. Deployment details

- **Terraform** creates the AWS platform. GitHub Actions only delivers
  application changes to it.
- The deploy workflow runs tests, builds and pushes SHA-tagged images using
  OIDC, applies the manifests, sets the new image, and waits for
  `kubectl rollout status`.
- If the rollout fails, the workflow runs `kubectl rollout undo` and prints
  diagnostics.
- The ALB Controller creates the ALB from the Ingress; HPA and CloudWatch run
  continuously after deployment.

---

## 5. Points that earn marks

### Containers

- Multi-stage Dockerfiles: build tools do not ship in the runtime image.
- Non-root users: backend UID 1000, frontend UID 101.
- Dropped Linux capabilities, no privilege escalation, read-only root filesystem.
- Health checks, `.dockerignore`, small runtime images.

### Kubernetes

- Separate frontend/backend Deployments and Services.
- **Liveness vs readiness:** liveness restarts a dead process and does not touch
  the DB; readiness checks the DB and removes unhealthy pods from traffic.
- **Requests vs limits:** requests are guaranteed/scheduling values and drive the
  HPA; limits cap CPU/memory.
- **Rolling update** with `maxUnavailable: 0`: new pod must be Ready before an old
  one is removed.
- **PDB** protects availability during voluntary disruptions.
- **HPA** uses `autoscaling/v2`, targets 60% CPU, min 2 / max 6, and slows
  scale-down to avoid flapping.
- `/api/compute` exists so the HPA demo uses real CPU load, not fake numbers.

### Security

- RDS is private and encrypted; port 5432 only from the EKS node security group.
- Backend is `ClusterIP`; only the frontend is exposed.
- Secrets are generated by Terraform and applied directly to a Kubernetes Secret.
- GitHub uses **OIDC**, so there are no long-lived AWS keys in the repo.
- ECR scans images on push; containers follow least privilege.

### Reliability and operations

- ReplicaSet replaces crashed pods.
- Readiness prevents traffic to pods that cannot reach the DB.
- Graceful shutdown and rolling updates avoid dropped requests.
- `kubectl rollout status` gates the pipeline; failure triggers rollback.
- CloudWatch Container Insights provides logs/metrics; `kubectl` commands provide
  events, pod status, HPA status, and rollout history.
- `terraform destroy` / `make destroy` removes everything to control cost.

### Good trade-offs to mention

- No service mesh or microservices: unnecessary complexity for this scope.
- Single NAT Gateway and local Terraform state: cheaper/simpler for a learning
  project; production would use one NAT per AZ and remote encrypted state.
- No HTTPS/custom domain yet; production would add ACM, a private EKS endpoint,
  Multi-AZ RDS, and versioned DB migrations.

---

## 6. What was actually tested (be honest)

| Item | Status |
|---|---|
| Local Docker Compose end-to-end: health, create/list pulse, stats, compute | **Yes** |
| Backend typecheck, 4/4 tests, build; frontend build | **Yes** |
| Docker images built | **Yes** |
| ECR push smoke test (then cleaned up) | **Yes** |
| Terraform `init`/`fmt`/`validate`/`plan` (79 resources) | **Yes** |
| Kubernetes manifests validated (12/12) | **Yes** |
| Full EKS/RDS/ALB kept running, live HPA/CloudWatch evidence | **No — cost** |

Say:

> "The app, containers, and manifests were tested locally and in Terraform. I did
> a small ECR push test and removed it. The full AWS environment is defined and
> validated, but I did not keep a live EKS cluster because of cost."

Never claim the live ALB/HPA/CloudWatch results were shown if they were not.

---

## 7. 40-second spoken script

> "MatchPulse is a small React and Node.js app that stores messages in
> PostgreSQL. I used it to demonstrate the full deployment path. Both services run
> in multi-stage, non-root containers. Locally, Docker Compose runs the database,
> backend, and frontend together.
>
> In AWS, Terraform creates the VPC, EKS cluster, private RDS database, ECR
> repositories, and IAM/OIDC roles. Kubernetes runs separate frontend and backend
> Deployments behind an ALB. Only the frontend is public; nginx proxies API calls
> to the internal backend. The backend has liveness/readiness probes, resource
> requests and limits, and graceful shutdown.
>
> GitHub Actions tests the code, pushes SHA-tagged images to ECR using short-lived
> OIDC credentials, deploys with kubectl, waits for the rollout, and rolls back on
> failure. The HPA scales the backend on CPU, and CloudWatch collects logs and
> metrics. I verified the app end-to-end locally and tested ECR pushes; the full
> AWS environment is Terraform-validated but not kept running because of cost."

---

## 8. Likely questions

**Why EKS, not Docker on one EC2?**
EKS gives self-healing, service discovery, rolling updates, and autoscaling
declaratively. The trade-off is complexity, so the app stays small.

**Why separate frontend and backend?**
Different lifecycles and scaling needs. Static frontend vs. CPU/DB-bound backend.

**Why proxy API calls through nginx?**
One public entry point, no CORS, and the backend stays `ClusterIP`.

**Why RDS instead of a database pod?**
Durable managed storage, backups, patching, and failover options without
StatefulSets/PVCs.

**How does HPA work?**
metrics-server reports CPU; HPA compares average usage to the CPU request and
adds/removes pods.

**Liveness vs readiness?**
Liveness restarts a dead process. Readiness controls traffic and may check the
DB. A DB outage should fail readiness, not liveness.

**How does GitHub deploy without AWS keys?**
GitHub OIDC token → AWS STS verifies repo/branch claims → temporary role
credentials.

**What happens during a rolling update?**
New pod starts and must become Ready before an old pod is removed
(`maxUnavailable: 0`). Rollback switches to the previous ReplicaSet.

**How are secrets protected?**
Terraform generates the DB password; a script writes it into a Kubernetes Secret.
Git contains only an example file. `.gitignore` excludes `.env`, tfvars, and state.

**What if a pod or the DB fails?**
ReplicaSet replaces crashed pods; readiness removes DB-dependent pods from
traffic; startup retries handle a slow RDS.

**Why Terraform?**
Reproducible, reviewable, repeatable infrastructure and one-command cleanup.

**What would you improve for production?**
HTTPS/ACM, private EKS endpoint, Multi-AZ RDS, remote encrypted Terraform state,
namespace-scoped CI RBAC, versioned migrations, WAF, image signing, Secrets
Manager.

---

## 9. Demo commands

**Local (no AWS cost):**

```bash
docker compose up --build -d
curl -s localhost:8080/healthz
curl -s localhost:8080/readyz
curl -s -X POST localhost:8080/api/pulses \
  -H 'Content-Type: application/json' \
  -d '{"author":"Teacher","message":"Hello from the demo"}'
curl -s localhost:8080/api/pulses
curl -s localhost:8080/api/stats
curl -s 'localhost:8080/api/compute?iterations=100000'
# UI: http://localhost:3000
docker compose down -v
```

**If a live cluster exists:**

```bash
make kubeconfig
kubectl -n matchpulse get pods,hpa,ingress -o wide
make verify
kubectl -n matchpulse get hpa backend -w   # terminal 1
make loadtest                             # terminal 2
make rollback
```

---

## 10. Files to show

| Point | File |
|---|---|
| Frontend/API proxy | `frontend/src/App.tsx`, `frontend/nginx/default.conf` |
| Backend routes + health | `backend/src/routes/pulses.ts`, `backend/src/routes/health.ts` |
| Validation + unit tests | `backend/src/lib/validate.ts`, `validate.test.ts` |
| Containers | `backend/Dockerfile`, `frontend/Dockerfile` |
| Deployment/probes/resources | `k8s/backend-deployment.yaml` |
| Autoscaling | `k8s/backend-hpa.yaml` |
| Public routing | `k8s/ingress.yaml` |
| Infrastructure | `infra/terraform/vpc.tf`, `eks.tf`, `rds.tf`, `github_oidc.tf` |
| CI/CD | `.github/workflows/ci.yml`, `.github/workflows/deploy.yml` |

Deep detail: [`ARCHITECTURE.md`](ARCHITECTURE.md) ·
Full demo/Q&A: [`TEACHER_GUIDE.md`](TEACHER_GUIDE.md)
