# Operations: scaling, rollouts, monitoring, debugging

This is the runbook you can follow during a demo. It also contains the commands
to capture evidence.

Set a shorter namespace variable for convenience:

```bash
export NS=matchpulse
```

---

## 1. Autoscaling demonstration

### What is configured

`k8s/backend-hpa.yaml`:

- minimum 2 replicas, maximum 6
- target: **60% average CPU utilization**
- utilization is measured against the container CPU **request** (`100m` in
  `backend-deployment.yaml`), not the limit (`500m`)

`metrics-server` (installed by `make addons`) provides the CPU data. The HPA
controller in the EKS control plane reads that data every 15 seconds.

### Run it

Terminal 1 — watch the HPA and pods:

```bash
kubectl -n matchpulse get hpa backend -w
# in another terminal, or after the test:
kubectl -n matchpulse get pods -l app=backend -w
```

Terminal 2 — generate load:

```bash
make loadtest
```

`loadtest/loadtest.js` ramps from 0 → 20 → 80 virtual users and calls the
CPU-bound `/api/compute` endpoint plus the normal read/write API.

The script also writes `kubectl get hpa` samples to a temporary file every 10
seconds and prints them at the end, so you get a timeline instead of a single
lucky screenshot.

### What to look for

The output will change while the test runs. The important columns are:

```text
NAME      REFERENCE            TARGETS         MINPODS   MAXPODS   REPLICAS
backend   Deployment/backend   <cpu>/60%       2         6         2
```

- `TARGETS` rises as load increases (for example `8%/60% → 95%/60%`).
- `REPLICAS` increases toward 6.
- After load stops, scale-down is slowed by a 60-second stabilization window,
  then the pods return to 2.

> Do not hardcode these values in a report. Run the test in your own account and
> paste the **actual** `kubectl get hpa` output.

### Capture the evidence

```bash
{
  echo "## HPA before"
  kubectl -n matchpulse get hpa backend
  echo "## Pods before"
  kubectl -n matchpulse get pods -l app=backend
  make loadtest
  echo "## HPA immediately after"
  kubectl -n matchpulse get hpa backend
  echo "## Pods after"
  kubectl -n matchpulse get pods -l app=backend
} 2>&1 | tee docs/evidence/autoscaling.txt
```

Create `docs/evidence/` first if it does not exist.

---

## 2. Rollout and rollback

### How the rollout is configured

Both Deployments use:

```yaml
strategy:
  type: RollingUpdate
  rollingUpdate:
    maxSurge: 1          # add one new pod before removing old ones
    maxUnavailable: 0    # never remove an old pod before a new one is ready
```

Readiness probes (`/readyz` for backend, `/healthz` for frontend) gate traffic.
A new pod must be ready before an old pod is removed, so a normal update does not
cause downtime.

### Perform a rolling update

Build and push a new tag:

```bash
make image-push TAG=v2
make deploy TAG=v2
```

Watch it:

```bash
kubectl -n matchpulse rollout status deploy/backend
kubectl -n matchpulse rollout status deploy/frontend
kubectl -n matchpulse rollout history deploy/backend
kubectl -n matchpulse get pods -l app=backend -w
```

The `kubernetes.io/change-cause` annotation records who deployed what:

```bash
kubectl -n matchpulse describe deploy/backend | grep -A2 "Annotations:"
```

### Roll back manually

```bash
kubectl -n matchpulse rollout undo deploy/backend
# or both services:
make rollback
# or one service:
./scripts/rollback.sh backend
```

Check:

```bash
kubectl -n matchpulse rollout history deploy/backend
kubectl -n matchpulse get pods -l app=backend
```

### Simulate a failed deployment (safe, no outage)

Point the backend at an image tag that does not exist:

```bash
# Replace with your registry/repo from: terraform -chdir=infra/terraform output -raw ecr_backend_url
BAD_IMAGE="$(terraform -chdir=infra/terraform output -raw ecr_backend_url):does-not-exist"

kubectl -n matchpulse set image deploy/backend backend="$BAD_IMAGE"

# In another terminal:
kubectl -n matchpulse get pods -l app=backend -w
```

You will see a new pod in `ImagePullBackOff`. Because `maxUnavailable: 0`, the
two old pods keep serving traffic. `kubectl rollout status` will eventually time
out. Now recover:

```bash
kubectl -n matchpulse rollout undo deploy/backend
kubectl -n matchpulse rollout status deploy/backend
kubectl -n matchpulse get pods -l app=backend
```

This is the same recovery path the GitHub Actions workflow uses automatically
when a rollout fails.

### Self-healing demonstration

Delete one backend pod and watch the Deployment replace it:

```bash
kubectl -n matchpulse delete pod -l app=backend --field-selector=status.phase=Running
kubectl -n matchpulse get pods -l app=backend -w
```

Or, on a node with cordon/drain (if more than one node):

```bash
kubectl get nodes
kubectl drain <node> --ignore-daemonsets --delete-emptydir-data
kubectl get pods -n matchpulse -o wide
kubectl uncordon <node>
```

The PodDisruptionBudgets keep at least one replica available during voluntary
disruptions.

---

## 3. Monitoring with CloudWatch

### Container logs

Log group pattern:

```text
/aws/containerinsights/<cluster-name>/application
```

With the default cluster name (`matchpulse`):

```bash
aws logs tail /aws/containerinsights/matchpulse/application --follow
```

Backend logs are JSON lines, for example:

```json
{"timestamp":"...","level":"info","service":"matchpulse-backend","message":"request completed","method":"GET","path":"/api/stats","status":200,"durationMs":3}
```

Useful CloudWatch Logs Insights query:

```sql
fields @timestamp, level, message, method, path, status, durationMs
| filter service = "matchpulse-backend"
| sort @timestamp desc
| limit 50
```

Errors only:

```sql
fields @timestamp, message, error
| filter level = "error"
| sort @timestamp desc
| limit 50
```

### Container metrics

CloudWatch → **Container Insights** provides:

- node CPU and memory
- pod CPU and memory
- running/desired pod counts
- restart counts and status

These are the same signals the HPA uses (through metrics-server), but with
history and dashboards.

### Kubernetes-native views

```bash
kubectl -n matchpulse top pods
kubectl -n matchpulse top nodes
kubectl -n matchpulse get hpa
kubectl -n matchpulse get events --sort-by=.lastTimestamp
```

---

## 4. Debugging cheat sheet

| Symptom | Command | What to look for |
|---|---|---|
| Pod not starting | `kubectl -n matchpulse describe pod <pod>` | Events at the bottom: image pull, secret, scheduling |
| App errors | `kubectl -n matchpulse logs deploy/backend --tail=100` | JSON `level:"error"`, stack traces |
| Crash loop | `kubectl -n matchpulse logs <pod> --previous` | Logs from the previous container instance |
| Readiness failing | `kubectl -n matchpulse describe pod <pod> \| grep -A5 Readiness` | Probe failures, 503 from `/readyz` |
| Database unreachable | `kubectl -n matchpulse exec deploy/backend -- getent hosts <rds-host>` | DNS resolution inside the pod |
| Secret values | `kubectl -n matchpulse get secret backend-secret -o jsonpath='{.data}'` | Base64 keys, not plaintext |
| HPA unknown CPU | `kubectl top pods -n matchpulse` | metrics-server availability |
| ALB missing | `kubectl -n kube-system logs deploy/aws-load-balancer-controller` | IAM/annotation/subnet-tag errors |
| Ingress address | `kubectl -n matchpulse describe ingress matchpulse` | Controller events, ALB state |
| Rollout stuck | `kubectl -n matchpulse rollout status deploy/backend` | Which pod is not ready |
| Recent events | `kubectl -n matchpulse get events --sort-by=.lastTimestamp` | Scheduling, probe, image, OOM events |
| Resource pressure | `kubectl -n matchpulse describe node <node>` | Allocated resources, pressure conditions |
| Container restarts | `kubectl -n matchpulse get pods` | `RESTARTS` count |

### Common failure examples

**`CreateContainerConfigError`** → `backend-secret` is missing. Run `make secret`.

**`CrashLoopBackOff` with `ECONNREFUSED` / `timeout`** → RDS security group or
subnet issue. Confirm RDS is `available`, port 5432 is allowed from the EKS node
security group, and the Secret has the right host.

**`ImagePullBackOff`** → wrong tag, repository, or permissions. Check
`make image-push TAG=...` and the ECR repository.

**`OOMKilled`** → the container exceeded its memory limit. Raise the limit or fix
a memory leak. (The load test is CPU-bound, not memory-bound.)

---

## 5. Resource requests vs limits

```yaml
resources:
  requests: { cpu: 100m, memory: 128Mi }
  limits:   { cpu: 500m, memory: 256Mi }
```

- **Requests** are used by the scheduler to place pods and by the HPA for CPU
  utilization. Too-small requests cause the HPA to scale aggressively.
- **Limits** cap resource usage. A CPU limit causes throttling; a memory limit
  causes `OOMKilled`.

The values were chosen so two small backend pods fit on the demo nodes while
still leaving room for the HPA to add replicas.

---

## 6. Quick health check

```bash
make verify
```

This prints the ALB URL, calls `/healthz` and `/api/stats`, and shows pods, HPAs,
and the Ingress.
