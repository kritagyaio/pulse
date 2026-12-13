# Teacher / viva guide

This page is written so you can **explain the project out loud** without
memorising it. It starts with a plain-English analogy, then a demo script, then a
file-by-file tour, then likely questions and short answers.

For a single, self-contained explanation of what the project is and how it works,
see [`PROJECT_EXPLANATION.md`](PROJECT_EXPLANATION.md).

---

## 0. The 20-second summary

> "MatchPulse is a small React and Node.js application. I containerised both
> services, wrote production-style Kubernetes manifests, provisioned the AWS
> infrastructure with Terraform, and built a GitHub Actions pipeline that tests,
> builds, pushes to ECR, deploys to EKS, verifies the rollout, and rolls back on
> failure. The clusters autoscale on CPU and send logs and metrics to
> CloudWatch."

---

## 1. What is actually in the project

| Area | Delivered |
|---|---|
| Application | React + TypeScript UI, Express + TypeScript API, PostgreSQL schema |
| Local run | Docker Compose (database + backend + frontend), verified end-to-end |
| Containers | Multi-stage Dockerfiles, non-root users, health checks, `.dockerignore` |
| Kubernetes | Namespace, ConfigMap, Secret, 2 Deployments, 2 Services, Ingress, 2 HPAs, 2 PDBs, probes, resources, rolling updates |
| AWS infrastructure | Terraform: VPC, EKS, RDS, ECR, IAM/OIDC, ALB controller IRSA, CloudWatch add-on |
| CI/CD | `ci.yml` (safe checks) and `deploy.yml` (OIDC → ECR → EKS → verify → rollback) |
| Autoscaling | HPA (2–6 backend pods at 60% CPU) + metrics-server + k6 load test |
| Observability | CloudWatch Container Insights + Fluent Bit logs, debugging guide |
| Operations | Scripts and Makefile for kubeconfig, secrets, deploy, load test, rollback, cleanup |
| Documentation | Architecture, deployment, operations, local dev, phases, evidence |

### Honesty rule (important)

Only claim what was executed:

- ✅ Executed here: local Docker stack, backend type check/tests/build, frontend
  build, Docker image builds, Kubernetes manifest schema validation, Terraform
  `init`/`fmt`/`validate`.
- ⏳ Requires your AWS account: `terraform apply`, a live EKS cluster, a real ALB,
  live HPA scaling, CloudWatch logs.

Say it like this:

> "The application, containers, and manifests were built and verified locally.
> The AWS environment is fully defined in Terraform and passes validation; it is
> created in a real account with `terraform apply`. I have local execution
> evidence, and the remaining evidence checklist is in `docs/EVIDENCE.md`."

Never present local output as if it came from AWS.

---

## 2. Explain the architecture with an analogy

Imagine a restaurant:

| AWS/Kubernetes piece | Restaurant equivalent |
|---|---|
| **ALB** | The front door / maître d' routing customers |
| **frontend pods (nginx)** | The dining room and menu — what the customer sees |
| **backend pods (Express)** | The kitchen — where the actual work happens |
| **RDS PostgreSQL** | The pantry — durable ingredients (data) |
| **ECR** | The supplier warehouse — stores the kitchen/dining-room "blueprints" (images) |
| **EKS** | The building and management — keeps the kitchen and dining room staffed |
| **HPA + metrics-server** | The manager who hires extra chefs when orders pile up |
| **Readiness probe** | "Is this chef ready to take orders?" |
| **Liveness probe** | "Is this chef still alive?" |
| **Rolling update** | Bring in new chefs one at a time before letting old ones leave |
| **CloudWatch** | The logbook and security cameras |

Then translate back to the request flow:

1. Customer enters through the **ALB**.
2. The **frontend** serves the page; for API calls, nginx walks the request to
   the **kitchen**.
3. The kitchen reads/writes the **pantry** (RDS).
4. The manager (**HPA**) watches how busy the kitchen is.
5. Everything is recorded by the cameras (**CloudWatch**).

---

## 3. Ten-minute demo script

### If AWS is available

```bash
# 1. Cluster and workloads
make kubeconfig
kubectl -n matchpulse get pods,hpa,ingress -o wide
make verify

# 2. Open the ALB URL in a browser, send a pulse.

# 3. Scaling
kubectl -n matchpulse get hpa backend -w      # terminal 1
make loadtest                                  # terminal 2

# 4. Rollback
kubectl -n matchpulse rollout history deploy/backend
make rollback
kubectl -n matchpulse rollout status deploy/backend

# 5. Logs
aws logs tail /aws/containerinsights/matchpulse/application --since 10m
```

### If AWS is not available (local demo)

```bash
# 1. Run the exact same containers locally
docker compose up --build -d
curl -s localhost:8080/healthz
curl -s localhost:8080/readyz
curl -s -X POST localhost:8080/api/pulses \
  -H 'Content-Type: application/json' \
  -d '{"author":"Teacher","message":"Hello from the demo"}'
curl -s localhost:3000/api/pulses

# 2. Show the UI
xdg-open http://localhost:3000     # macOS: open ...

# 3. Show the manifests that produce the AWS deployment
ls k8s
sed -n '1,120p' k8s/backend-deployment.yaml
sed -n '1,120p' k8s/backend-hpa.yaml

# 4. Show the pipeline
sed -n '1,160p' .github/workflows/deploy.yml

# 5. Show the evidence
sed -n '1,120p' docs/EVIDENCE.md
```

For a scripted local rollout/rollback demo that needs no AWS account, see
[`ROLLOUT_DEMO.md`](ROLLOUT_DEMO.md).

Finish with the honest statement from section 1.

---

## 4. File-by-file tour (what to say)

### Application

| File | Say this |
|---|---|
| `backend/src/index.ts` | "Starts the server only after the DB is reachable, and shuts down gracefully on SIGTERM." |
| `backend/src/db.ts` | "One connection pool, idempotent schema creation, retry loop for RDS startup." |
| `backend/src/routes/health.ts` | "Liveness does not touch the DB; readiness checks the DB so we never route traffic to a pod that cannot serve." |
| `backend/src/routes/pulses.ts` | "The API. Validation is a pure function so it is easy to unit test." |
| `backend/src/lib/validate.ts` | "Pure validation, no Express, no database." |
| `backend/src/lib/compute.ts` | "A deliberately CPU-bound endpoint used only to demonstrate HPA honestly." |
| `frontend/src/App.tsx` | "Loads pulses/stats, polls every 10s, sends new pulses." |
| `frontend/nginx/default.conf` | "Serves the SPA, answers `/healthz`, and proxies `/api` to the internal backend." |

### Containers

| File | Say this |
|---|---|
| `backend/Dockerfile` | "Three stages: deps, build, runtime. Runtime copies only `dist` and production `node_modules`, runs as `node`, not root." |
| `frontend/Dockerfile` | "Build the bundle with Node, then serve it with unprivileged nginx on 8080." |
| `*.dockerignore` | "Keeps `node_modules`, `.env`, and build output out of the context." |

### Kubernetes

| File | Say this |
|---|---|
| `k8s/backend-deployment.yaml` | "2 replicas, readiness on `/readyz`, liveness on `/healthz`, CPU/memory requests and limits, non-root, read-only root FS, `maxUnavailable: 0`." |
| `k8s/frontend-deployment.yaml` | "Same pattern with UID 101 for unprivileged nginx." |
| `k8s/configmap.yaml` | "Non-sensitive configuration only." |
| `scripts/create-secret.sh` | "Reads the generated DB password from Terraform and writes it directly into a Kubernetes Secret." |
| `k8s/backend-service.yaml` | "ClusterIP, so the backend is not publicly reachable." |
| `k8s/ingress.yaml` | "ALB annotations: internet-facing, target-type ip, route `/` to the frontend." |
| `k8s/backend-hpa.yaml` | "2–6 replicas at 60% average CPU, with scale-down stabilization." |
| `k8s/backend-pdb.yaml` | "Keeps at least one backend pod available during voluntary disruptions." |

### Infrastructure

| File | Say this |
|---|---|
| `infra/terraform/vpc.tf` | "2 AZs, public subnets for the ALB/NAT, private subnets for nodes and RDS, ELB discovery tags." |
| `infra/terraform/eks.tf` | "Managed control plane, managed node group, core add-ons, access entries." |
| `infra/terraform/rds.tf` | "Private PostgreSQL, encrypted, restricted security group, generated password." |
| `infra/terraform/ecr.tf` | "Two private repos, scan-on-push, lifecycle policy." |
| `infra/terraform/github_oidc.tf` | "GitHub OIDC provider, trust policy restricted to main, ECR/EKS permissions, EKS access entry, ALB IRSA role." |
| `infra/terraform/observability.tf` | "CloudWatch agent + Fluent Bit through the EKS add-on, with an IRSA role." |

### CI/CD

| File | Say this |
|---|---|
| `.github/workflows/ci.yml` | "Runs on PRs: tests, builds, Docker builds, Terraform format/validate. No AWS access." |
| `.github/workflows/deploy.yml` | "On main: tests → OIDC → build/push SHA tags → apply → set image → rollout status → automatic rollback + diagnostics on failure." |

### Operations

| File | Say this |
|---|---|
| `scripts/install-addons.sh` | "Helm installs the ALB controller and metrics-server." |
| `scripts/build-push.sh` | "ECR login, build, push a versioned tag and `latest`." |
| `scripts/deploy.sh` | "Apply, create the Secret if missing, set images, wait for rollout." |
| `scripts/loadtest.sh` | "Runs k6 and records HPA samples every 10 seconds." |
| `scripts/rollback.sh` | "`kubectl rollout undo` with status and history." |
| `scripts/cleanup.sh` | "Deletes the Ingress first so the ALB is removed, then destroys the infrastructure." |

---

## 5. Likely questions and short answers

**Q: Why EKS instead of running Docker on an EC2 instance?**
A single EC2 box can run containers, but then I would have to build health
checks, restarts, rolling updates, service discovery, and scaling myself. EKS
gives those declaratively. The cost is complexity, which is why the project stays
small.

**Q: Why not put the frontend and backend in one container?**
They have different lifecycles and scaling needs. The frontend is static files;
the backend is CPU/DB-bound. Separate images let me scale, deploy, and roll back
them independently.

**Q: Why is the backend not exposed publicly?**
Only nginx needs to be public. The backend Service is `ClusterIP`, and nginx
proxies `/api/*` internally. This reduces attack surface and avoids CORS.

**Q: Why use RDS instead of a PostgreSQL pod?**
State is the risky part. RDS handles backups, patching, storage, and (optionally)
Multi-AZ failover. A database pod would add StatefulSets, PVCs, and backup
responsibility.

**Q: How does the HPA work?**
`metrics-server` collects CPU usage from kubelets. The HPA compares average CPU
usage to the container's CPU **request**. Above 60%, it adds pods. It uses the
`autoscaling/v2` API and has a scale-down stabilization window to prevent
flapping.

**Q: What is the difference between requests and limits?**
Requests are guaranteed/scheduling values and are what the HPA uses. Limits cap
usage: CPU is throttled, memory causes `OOMKilled`.

**Q: Difference between liveness and readiness?**
Liveness asks "should this container be restarted?" It must not depend on
external services. Readiness asks "should this pod receive traffic?" It can check
the database. A failing readiness removes the pod from the Service endpoints
without restarting it.

**Q: Why `maxUnavailable: 0`?**
During a rolling update, Kubernetes must bring up a new pod and see it become
Ready before removing an old one. That keeps capacity during the deploy.

**Q: How does the rollback work?**
Each rollout creates a new ReplicaSet. `kubectl rollout undo` switches back to the
previous ReplicaSet. CI does this automatically when `rollout status` fails.

**Q: How does GitHub authenticate to AWS without keys?**
GitHub issues an OIDC token describing the repo, branch, and workflow. AWS STS
checks the token against the OIDC provider and the trust policy (the
`repository` claim must be `OWNER/REPO` and the `ref` claim must be
`refs/heads/main`), then returns temporary credentials.

**Q: What are the two authorization layers?**
AWS IAM decides whether the GitHub role can push to ECR and call EKS. Kubernetes
(EKS access entries/RBAC) decides what that role can do inside the cluster.

**Q: How are secrets kept out of the repo?**
The RDS password is generated by Terraform, stored in Terraform state, and
written directly to a Kubernetes Secret by a script. Git only contains an example
file with placeholders. `.gitignore` excludes `.env`, `*.tfvars`, and state.

**Q: Why is the database private?**
RDS has no public endpoint and its security group only accepts 5432 from the EKS
node security group. Pods in the VPC can reach it; the internet cannot.

**Q: How do containers avoid running as root?**
Backend uses the `node` user (UID 1000); frontend uses `nginx-unprivileged`
(UID 101). Both drop Linux capabilities and disallow privilege escalation. The
backend also has a read-only root filesystem with an `emptyDir` for `/tmp`.

**Q: How do you know the deployment succeeded?**
`kubectl rollout status` waits for the Deployment to report the new ReplicaSet as
complete. CI also prints pods/HPAs/Ingress and fails the workflow if the rollout
times out.

**Q: What happens if a pod crashes?**
The ReplicaSet controller creates a replacement. If a container fails its
liveness probe, kubelet restarts it. The PDB protects availability during planned
drains.

**Q: What would you improve for production?**
HTTPS via ACM, private EKS endpoint, Multi-AZ RDS, remote Terraform state,
namespace-scoped RBAC for CI, versioned DB migrations, WAF/rate limiting, image
digest pinning and signing, and proper secret management (AWS Secrets Manager +
External Secrets). The full list is in `docs/ARCHITECTURE.md`.

**Q: What was the hardest part?**
A good honest answer: making the networking coherent — private subnets, the ALB
controller's subnet discovery tags, the RDS security group, and the frontend →
backend proxy all have to line up. Also making the HPA demonstration real instead
of fake, which is why there is a dedicated CPU-bound endpoint and a k6 script.

**Q: Why a CPU-bound `/api/compute` endpoint?**
Normal DB reads may not create enough CPU pressure to trigger the HPA quickly and
reliably. The endpoint exists purely to generate honest, measurable CPU load
during the scaling demo. It is documented as a demo endpoint.

**Q: How much does this cost?**
Roughly `$0.20–0.30/hour` while running (EKS, NAT, nodes, RDS, ALB). The project
is designed to be destroyed with `make destroy`; that is part of the demo.

**Q: What is Terraform doing that the console could not?**
It makes the infrastructure reproducible and reviewable: the same code creates
the same VPC, roles, cluster, and database. Console clicks are undocumented and
hard to reproduce or clean up.

---

## 6. If the teacher asks you to change something live

| Request | Command |
|---|---|
| "Send more traffic" | `make loadtest` (or raise the stages in `loadtest/loadtest.js`) |
| "Scale the backend now" | `kubectl -n matchpulse scale deploy/backend --replicas=4` |
| "Show the HPA limits" | `kubectl -n matchpulse get hpa backend -o yaml` |
| "Break a deployment safely" | Follow the bad-image exercise in `docs/OPERATIONS.md#simulate-a-failed-deployment-safe-no-outage` |
| "Roll it back" | `make rollback` |
| "Show logs" | `kubectl -n matchpulse logs deploy/backend --tail=50` |
| "Show events" | `kubectl -n matchpulse get events --sort-by=.lastTimestamp` |
| "Open the app without the ALB" | `make port-forward` then `http://localhost:8081` |
| "Show the pipeline" | `.github/workflows/deploy.yml` |

---

## 7. Evidence to show

1. `docs/EVIDENCE.md` — actual local test/build/run output.
2. If AWS was deployed:
   - `kubectl -n matchpulse get pods,hpa,ingress -o wide`
   - the ALB URL working in a browser,
   - HPA before/during/after `make loadtest`,
   - `kubectl rollout history` and a successful rollback,
   - a CloudWatch log snippet.

Use the capture commands in
[`OPERATIONS.md`](OPERATIONS.md#capture-the-evidence).

---

## 8. Glossary

| Term | Meaning |
|---|---|
| **Pod** | Smallest deployable unit; one or more containers |
| **Deployment** | Declares desired pod replicas and rolling update strategy |
| **ReplicaSet** | Ensures the requested number of pods exist; keeps old versions for rollback |
| **Service** | Stable virtual IP/DNS name for a set of pods |
| **Ingress** | HTTP routing rule; the ALB controller turns it into an ALB |
| **ConfigMap** | Non-sensitive configuration |
| **Secret** | Sensitive configuration, stored separately from images |
| **HPA** | HorizontalPodAutoscaler; changes replica count based on metrics |
| **PDB** | PodDisruptionBudget; limits voluntary disruptions |
| **IRSA** | IAM Roles for Service Accounts; pod-level AWS permissions |
| **OIDC** | Token-based federation used by GitHub Actions → AWS |
| **ECR** | Elastic Container Registry |
| **EKS** | Elastic Kubernetes Service |
| **RDS** | Relational Database Service |
| **ALB** | Application Load Balancer |
