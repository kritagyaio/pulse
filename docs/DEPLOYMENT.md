# Deployment guide

This is the long version of the deployment steps. Every command is copy-paste
friendly. The short version is in the [README](../README.md#deploy-to-aws-short-version).

---

## 0. Prerequisites

| Tool | Version | Check |
|---|---|---|
| AWS CLI | v2 recommended | `aws --version` |
| Terraform | ≥ 1.6 | `terraform version` |
| kubectl | matching cluster (1.30.x) | `kubectl version --client` |
| Helm | ≥ 3.14 | `helm version` |
| Docker | any recent | `docker version` |
| Node.js | ≥ 20 (only for local dev) | `node --version` |
| k6 | optional, for the scaling demo | `k6 version` |

You also need:

- an AWS account with permissions to create VPC, EKS, RDS, ECR, IAM, and
  CloudWatch resources,
- a GitHub repository for this project (for CI/CD),
- an IAM principal configured locally (`aws sts get-caller-identity` must work).

### Cost warning

EKS, NAT Gateway, RDS, and the ALB are **not** free tier. A rough estimate while
everything is running:

| Resource | Approx. monthly |
|---|---|
| EKS control plane | ~$73 |
| 2 × t3.small nodes | ~$30 |
| NAT Gateway + data | ~$33 |
| RDS db.t4g.micro + 20 GB | ~$15 |
| ALB | ~$16 + traffic |
| **Total** | **~$170/month (~$0.23/hour)** |

Destroy the environment when you are done. See
[Cleanup](#9-cleanup).

---

## 1. Configure Terraform

```bash
cd infra/terraform
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`:

```hcl
aws_region = "us-east-1"
project_name = "matchpulse"
github_repository = "YOUR_GITHUB_USER/pulse"

# Restrict the public EKS API endpoint to your IP:
#   curl -s https://checkip.amazonaws.com
cluster_endpoint_public_access_cidrs = ["203.0.113.10/32"]
```

> `github_repository` must match the GitHub repo exactly (`owner/repo`). It is
> used in the OIDC trust policy, so only that repository's `main` branch can
> assume the deploy role.

Initialize and review:

```bash
terraform init
terraform fmt -recursive
terraform validate
terraform plan
```

Then create the infrastructure:

```bash
terraform apply
```

This takes roughly 15–20 minutes (EKS and RDS are the slow parts). It creates:

- VPC with 2 public and 2 private subnets, single NAT gateway
- EKS cluster + managed node group (2 × t3.small)
- RDS PostgreSQL 16 (private, encrypted) with a generated password
- Two ECR repositories
- GitHub OIDC provider + deploy role + EKS access entry
- IRSA role for the AWS Load Balancer Controller
- CloudWatch observability add-on + IRSA role

Useful outputs:

```bash
terraform output
terraform output -raw cluster_name
terraform output -raw github_deploy_role_arn
terraform output -raw rds_address
terraform output -raw ecr_backend_url
```

### Important: Terraform state contains the database password

`terraform.tfstate` contains the generated RDS password. That is acceptable for
a local learning project, but:

- never commit `terraform.tfstate` (it is in `.gitignore`),
- for a shared deployment, configure an encrypted S3 backend with DynamoDB
  locking. Add a backend block in `versions.tf` and re-run `terraform init
  -migrate-state`.

---

## 2. Point kubectl at the cluster

From the repository root:

```bash
make kubeconfig
```

Equivalent to:

```bash
aws eks update-kubeconfig \
  --name "$(terraform -chdir=infra/terraform output -raw cluster_name)" \
  --region "$(terraform -chdir=infra/terraform output -raw aws_region)"
kubectl get nodes
```

If `kubectl` says `Unauthorized`, the IAM principal you are using is not the one
that created the cluster. Add an EKS access entry for it, or re-run Terraform
with that principal. The identity that ran `terraform apply` is made a cluster
administrator by the module.

---

## 3. Install cluster add-ons

```bash
make addons
```

This installs, via Helm:

1. **AWS Load Balancer Controller** (uses the IRSA role created by Terraform)
2. **metrics-server** (required by the HPA)

Verify:

```bash
kubectl -n kube-system get deployment
kubectl -n kube-system get pods | grep -E 'load-balancer|metrics-server'
```

> `metrics-server` is installed with `--kubelet-insecure-tls`. This is common on
> EKS because the kubelet serving certificate is not trusted by the pod by
> default. It is acceptable for this learning cluster; a stricter production
> setup can configure proper kubelet certificate trust.

The CloudWatch observability add-on is installed by Terraform itself. Check:

```bash
kubectl -n amazon-cloudwatch get pods
```

---

## 4. Create the database Secret

The first deployment needs a Kubernetes Secret with the RDS connection values.
The script reads them from Terraform outputs and applies the Secret directly:

```bash
make secret
```

Verify without printing the password:

```bash
kubectl -n matchpulse get secret backend-secret
kubectl -n matchpulse get secret backend-secret -o jsonpath='{.data}' | jq 'keys'
```

> The `make deploy` script creates the Secret automatically if it is missing, so
> this step is optional, but doing it explicitly makes the flow easier to explain.

---

## 5. Build and push images to ECR

```bash
make image-push TAG=v1
```

What happens:

1. Reads the ECR URLs from Terraform outputs.
2. Logs Docker in to ECR using a short-lived token.
3. Builds `backend` and `frontend` images.
4. Pushes `:v1` **and** `:latest` tags.

Check:

```bash
aws ecr list-images \
  --repository-name matchpulse-backend \
  --region "$(terraform -chdir=infra/terraform output -raw aws_region)"
```

You can also build locally without AWS:

```bash
docker build -t matchpulse-backend:local backend
docker build -t matchpulse-frontend:local frontend
```

---

## 6. Deploy

```bash
make deploy TAG=v1
```

This:

1. applies all manifests in `k8s/`,
2. creates the Secret if needed,
3. updates both Deployments to the `v1` images,
4. waits for `kubectl rollout status`,
5. prints Deployments, Pods, HPAs, and Ingress.

Watch the pods:

```bash
kubectl -n matchpulse get pods -w
```

The ALB can take 2–4 minutes to become active after the Ingress is created.

---

## 7. Verify the application

```bash
make verify
```

Or manually:

```bash
HOST=$(kubectl -n matchpulse get ingress matchpulse \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')

curl -s "http://$HOST/healthz"
curl -s "http://$HOST/api/stats"
curl -s -X POST "http://$HOST/api/pulses" \
  -H 'Content-Type: application/json' \
  -d '{"author":"Ada","message":"Deployed on EKS"}'
curl -s "http://$HOST/api/pulses"
```

Open `http://$HOST` in a browser.

You can also bypass the ALB for a quick check:

```bash
make port-forward        # then open http://localhost:8081
```

---

## 8. GitHub Actions CI/CD

### 8.1 Repository variables

In GitHub: **Settings → Secrets and variables → Actions → Variables**, add:

| Variable | Command |
|---|---|
| `AWS_DEPLOY_ROLE_ARN` | `terraform -chdir=infra/terraform output -raw github_deploy_role_arn` |
| `AWS_REGION` | e.g. `us-east-1` |
| `EKS_CLUSTER_NAME` | `terraform -chdir=infra/terraform output -raw cluster_name` |

No long-lived secrets are needed. The workflow requests an OIDC token, assumes
the role, and receives temporary credentials.

### 8.2 Push to main

```bash
git add .
git commit -m "Deploy MatchPulse"
git push origin main
```

The **Deploy to EKS** workflow runs:

1. backend type check, tests, build
2. frontend build
3. Docker build + push (`:${GITHUB_SHA::7}`)
4. `kubectl apply -f k8s/`
5. `kubectl set image ...`
6. `kubectl rollout status`
7. rollback + diagnostics if the rollout fails

Watch it under the **Actions** tab. The **CI** workflow runs on pull requests
and feature branches and never touches AWS.

### 8.3 How the OIDC trust works

`infra/terraform/github_oidc.tf` creates:

- an OIDC provider for `token.actions.githubusercontent.com`,
- a role whose trust policy only accepts the configured repository
  (`token.actions.githubusercontent.com:repository`) and the `main` branch
  (`token.actions.githubusercontent.com:ref = refs/heads/main`),
- an inline policy allowing ECR push and `eks:DescribeCluster`,
- an EKS access entry so that role can deploy inside the cluster.

There are two layers: **AWS IAM** decides whether GitHub may assume the role;
**Kubernetes RBAC/access entries** decide what the role may do inside the cluster.

---

## 9. Cleanup

Destroy everything in the correct order so the VPC is not blocked by a lingering
ALB:

```bash
make destroy
```

The script:

1. deletes the Ingress first (tells the controller to delete the ALB),
2. waits for the ALB to disappear,
3. deletes the remaining Kubernetes resources,
4. runs `terraform destroy -auto-approve`.

If Terraform still fails because the VPC has dependencies, check:

- **EC2 → Load Balancers** for leftover ALBs,
- **EC2 → Load Balancer Target Groups**,
- **CloudWatch → Log groups** (log groups may remain; delete
  `/aws/containerinsights/matchpulse/*` manually),
- **ECR** repositories should be force-deleted by Terraform.

RDS is configured with `skip_final_snapshot = true` and
`deletion_protection = false` so cleanup is cheap and reliable for a learning
project.

---

## 10. Troubleshooting

### Pods stuck in `CreateContainerConfigError`

The Secret is missing. Run:

```bash
make secret
kubectl -n matchpulse describe pod <pod>
```

### Backend `CrashLoopBackOff`

```bash
kubectl -n matchpulse logs deploy/backend --tail=100
kubectl -n matchpulse describe pod <pod>
```

Common causes:

- RDS not reachable → check that RDS is `available`, the security group allows
  the EKS node security group on 5432, and `PGSSLMODE=require` is set.
- Wrong Secret values → re-run `make secret` and restart:
  `kubectl -n matchpulse rollout restart deploy/backend`.

### Pods in `ImagePullBackOff`

- Check the image URI/tag exists in ECR.
- Confirm the node role has ECR read permissions (the EKS module adds
  `AmazonEC2ContainerRegistryReadOnly` by default).
- Re-run `make image-push TAG=...` and `make deploy TAG=...`.

### Ingress has no address

```bash
kubectl -n kube-system logs deploy/aws-load-balancer-controller --tail=100
kubectl describe ingress matchpulse -n matchpulse
kubectl get pods -n kube-system | grep load-balancer
```

Check:

- the controller pods are Running,
- the ALB controller role ARN annotation is present on its ServiceAccount,
- public subnets have the `kubernetes.io/role/elb=1` tag (Terraform does this).

### HPA shows `<unknown>` for CPU

```bash
kubectl top pods -n matchpulse
kubectl -n kube-system get pods | grep metrics-server
```

If `kubectl top` fails, metrics-server is not ready. Wait, then check its logs.

### Terraform apply fails creating the CloudWatch add-on

EKS add-on versions differ by region. Try again (versions resolve to the latest
compatible) or remove `observability.tf` temporarily and install the add-on later
from the AWS console. The rest of the project does not depend on it.

### `kubectl` unauthorized after using a new IAM user

```bash
aws eks list-access-entries --cluster-name matchpulse
```

Add an access entry for the new principal, or run Terraform with that principal.

### Rolling update appears stuck

```bash
kubectl -n matchpulse rollout status deploy/backend
kubectl -n matchpulse describe pod <new-pod>
kubectl -n matchpulse logs <new-pod>
kubectl -n matchpulse rollout undo deploy/backend
```

A new pod that never becomes ready prevents `maxUnavailable: 0` from removing
old pods — which is exactly the safety property we want.

---

## 11. What was verified in this repository

- Local Docker Compose stack: executed end-to-end (see
  [`EVIDENCE.md`](EVIDENCE.md)).
- Backend type check, unit tests, and production build: executed.
- Frontend production build: executed.
- Docker images for both services: built.
- Kubernetes manifests: validated with `kubeconform` (12/12 valid).
- Terraform: `terraform init`, `fmt`, and `validate` succeeded.

AWS deployment itself requires **your** AWS account. The infrastructure code is
ready, but no AWS resources are claimed to exist until you run `terraform apply`
and capture the output.
