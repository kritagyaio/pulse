# Load testing

`loadtest.js` is a [k6](https://k6.io) script that generates real traffic to the
application so the backend HorizontalPodAutoscaler can be demonstrated honestly.

## Run against the EKS deployment

```bash
# Install k6 first (https://k6.io/docs/get-started/installation/)
./scripts/loadtest.sh
```

The script resolves the ALB URL from the Ingress, runs the load test, and records
`kubectl get hpa` samples every 10 seconds. Attach that output as evidence.

## Run against the local Docker stack

```bash
BASE_URL=http://localhost:3000 ./scripts/loadtest.sh
```

## What the test does

- Ramps from 0 to 20 virtual users, then to 80, then back to 0.
- Calls `/api/compute` (deliberately CPU-bound) to raise backend CPU.
- Calls `/api/pulses` to exercise the database read path.
- Creates pulses ~20% of the time to exercise the write path.

## Capture the scaling evidence

In a second terminal:

```bash
kubectl get hpa backend -n matchpulse -w
kubectl get pods -n matchpulse -w
```

You should see the backend scale from 2 replicas up to a maximum of 6, then
scale back down after the load stops.
