# Rollout and rollback demo (local, no AWS cost)

This demo runs the real Kubernetes manifests in a local **kind** cluster. It
shows the same rolling-update and rollback behaviour used on EKS, without
creating AWS resources.

## What you need

- Docker
- `kind`
- `kubectl`
- No AWS account or credentials

## 1. Start the demo environment

```bash
./scripts/demo-local-rollout.sh up
```

This creates a kind cluster, builds the images, deploys PostgreSQL, backend, and
frontend, and starts the backend on version `v1`.

In a second terminal, expose the frontend:

```bash
kubectl -n matchpulse port-forward svc/frontend 8081:8080
```

Open `http://localhost:8081`, send a pulse, and confirm the feed works.

## 2. Show the starting state

```bash
kubectl -n matchpulse get pods -l app=backend -o wide
kubectl -n matchpulse get rs -l app=backend
kubectl -n matchpulse rollout history deployment/backend
curl -s localhost:8081/api/stats
```

Expected: 2 backend pods, version `v1`.

Optional: watch pods change in a third terminal:

```bash
kubectl -n matchpulse get pods -l app=backend -w
```

## 3. Perform a rolling update

```bash
./scripts/demo-local-rollout.sh rollout
```

Expected:

- new pods use `matchpulse-backend:demo-v2`
- `curl -s localhost:8081/api/stats` shows `"version":"v2"`
- a new ReplicaSet appears
- the old ReplicaSet is scaled to zero

During the rollout you should briefly see **3 pods** because the Deployment uses:

```yaml
strategy:
  type: RollingUpdate
  rollingUpdate:
    maxSurge: 1
    maxUnavailable: 0
```

Kubernetes starts a new pod, waits for it to become **Ready**, then removes an old
pod. Capacity never drops below the requested 2 replicas.

## 4. Roll back

```bash
./scripts/demo-local-rollout.sh rollback
```

Expected:

- version returns to `v1`
- pods return to `matchpulse-backend:latest`
- the previous ReplicaSet is scaled back up
- `rollout history` shows a new revision number for the undo

## 5. Clean up

```bash
./scripts/demo-local-rollout.sh down
```

This deletes the kind cluster. No AWS resources were created.

---

## What to say while demonstrating

> "This is a Kubernetes Deployment with two replicas and a RollingUpdate strategy.
> `maxUnavailable: 0` means Kubernetes must make a new pod Ready before removing
> an old one, so there is no downtime. Changing the pod template creates a new
> ReplicaSet. The readiness probe checks that the pod can serve traffic before it
> receives requests. If the new version is bad, `kubectl rollout undo` scales the
> previous ReplicaSet back up and restores the old version."

Tie it back to CI/CD:

> "The real GitHub Actions pipeline does the same operations with
> `kubectl set image` and `kubectl rollout status`. If the rollout times out, the
> workflow automatically runs `kubectl rollout undo`."

## Manual commands (same demo without the helper script)

If you prefer to show the raw commands:

```bash
kubectl -n matchpulse patch deployment backend --type=strategic -p \
  '{"spec":{"template":{"spec":{"containers":[{"name":"backend","image":"matchpulse-backend:demo-v2","env":[{"name":"APP_VERSION","value":"v2"}]}]}}}}'

kubectl -n matchpulse rollout status deployment/backend --timeout=180s
kubectl -n matchpulse get pods -l app=backend \
  -o custom-columns=NAME:.metadata.name,IMAGE:.spec.containers[0].image,READY:.status.containerStatuses[0].ready

kubectl -n matchpulse rollout undo deployment/backend
kubectl -n matchpulse rollout status deployment/backend --timeout=180s
kubectl -n matchpulse rollout history deployment/backend
```

## Honest note for the teacher

In this local demo, `demo-v2` is the same image content with a different tag,
plus the `APP_VERSION=v2` environment variable. In the real pipeline, every
commit-SHA tag is a different build. The Kubernetes rollout and rollback
mechanism is identical; only the source of the new image differs.
