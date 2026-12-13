Project: MatchPulse — Cloud-Native Microservices Deployment on AWS EKS

Project Objective

Build a cloud-native microservices deployment platform using AWS, Docker, and Kubernetes.

The objective is not merely to containerize and deploy an application. The project should demonstrate practical knowledge of cloud infrastructure, container orchestration, automated CI/CD, horizontal scaling, application reliability, deployment strategies, and observability.

The final result should resemble a small production-inspired cloud deployment environment while remaining manageable for an individual developer to understand, implement, maintain, and explain during technical interviews.

0. Implementation Notes (Learning Build)

The starting repository contained only this specification, so there was no existing MatchPulse application to inspect.

To keep the project faithful to its main goal (infrastructure and deployment engineering) while remaining learnable, the following decisions were made:

- A deliberately small React + TypeScript frontend and Node.js + Express backend were built as Phase 0. The application is only as complex as needed to demonstrate containers, database connectivity, health checks, and scaling.
- Docker Compose provides a local, production-shaped stack (PostgreSQL + backend + frontend) that can be executed without AWS.
- Terraform provisions the AWS infrastructure (VPC, EKS, RDS, ECR, IAM/OIDC, CloudWatch) instead of relying on manual console steps.
- The AWS Load Balancer Controller and metrics-server are installed with Helm through a script; the CloudWatch observability add-on is installed by Terraform.
- k6 is used for real load generation, and the backend exposes a documented CPU-bound endpoint so HPA behaviour can be demonstrated honestly.
- The backend is intentionally internal: the frontend nginx pod proxies `/api/*` to the backend ClusterIP Service. Only the frontend is reachable through the ALB.
- Kubernetes manifests are plain YAML (no Helm charts for the application) so each field can be read and explained.
- The level of complexity is intentionally "intermediate": no service mesh, no event streaming, no custom operators, and no unnecessary microservices.

Where this document says "existing application", read it as "the MatchPulse application in this repository". The implementation details, file map, commands, and viva explanations are documented in `README.md`, `docs/ARCHITECTURE.md`, `docs/PHASES.md`, and `docs/TEACHER_GUIDE.md`.

1. Existing Application

Use the MatchPulse application in this repository as the base application.

Because the repository started empty, the base application was created in Phase 0 following the same goals: a React + TypeScript frontend, a Node.js + Express backend, a clear API surface, PostgreSQL integration, and environment-based configuration. The application code is intentionally minimal and readable.

If this project were started from an existing repository instead, the same inspection steps would apply:

- Inspect the existing repository and understand its architecture.
- Identify the frontend, backend, API routes, database integration, and environment variables.
- Understand how the application currently runs locally.
- Identify existing functionality that should be preserved.
- Do not unnecessarily rewrite or replace working application code.

The primary focus is infrastructure and deployment engineering, not building an entirely new product.

2. Target Architecture

Implement the following architecture:

- React + TypeScript frontend.
- Node.js + Express backend API.
- Amazon RDS PostgreSQL for persistent storage.
- Docker for containerizing application services.
- Amazon ECR for container image storage.
- Amazon EKS for Kubernetes orchestration.
- AWS Load Balancer Controller for external traffic routing.
- Kubernetes Services for internal communication.
- Kubernetes HPA for automatic scaling.
- GitHub Actions for CI/CD.
- AWS CloudWatch for logs and monitoring.

Keep the frontend and backend independently deployable.

Use managed AWS services where they provide a clear operational benefit.

3. Docker Implementation

Create production-ready Dockerfiles for frontend and backend.

Requirements:

- Multi-stage Docker builds where appropriate.
- Minimize image sizes.
- Avoid running containers as root.
- Configure environment variables correctly.
- Implement appropriate container ports.
- Add .dockerignore files.
- Ensure both services work locally before deploying to AWS.

Build and publish versioned images to Amazon ECR.

4. Kubernetes Implementation

Create Kubernetes manifests for:

- Frontend Deployment.
- Backend Deployment.
- Frontend Service.
- Backend Service.
- Ingress.
- ConfigMaps.
- Secrets.
- Horizontal Pod Autoscalers.

Include:

- Resource requests and limits.
- Readiness probes.
- Liveness probes.
- Appropriate replica configurations.
- Rolling update strategies.
- Internal service discovery.
- Persistent application configuration.

The frontend should be externally accessible through the ingress/load balancer, while the backend should preferably remain internally accessible unless external access is explicitly required.

5. Autoscaling

Implement Horizontal Pod Autoscaling for the backend.

Requirements:

- Configure minimum and maximum replicas.
- Configure CPU-based scaling thresholds.
- Install or configure the necessary metrics provider.
- Create a load-testing script to generate application traffic.
- Demonstrate scaling behaviour.
- Document the results with actual Kubernetes output.

Avoid fake scaling demonstrations or hardcoded screenshots.

6. CI/CD Automation

Create GitHub Actions workflows.

The pipeline should:

1. Trigger on relevant repository changes.
2. Run available application tests.
3. Build Docker images.
4. Authenticate with AWS securely.
5. Push images to Amazon ECR.
6. Deploy updated images to EKS.
7. Verify rollout completion.
8. Report deployment failures.

Use GitHub Actions OIDC with AWS IAM roles instead of storing long-lived AWS access keys in GitHub secrets.

7. Reliability and Deployment Strategies

Implement and demonstrate:

- Kubernetes rolling updates.
- Deployment health checks.
- Rollback to previous versions.
- Automatic replacement of unhealthy pods.
- Controlled resource allocation.
- Failure investigation through logs and Kubernetes events.

The deployment process should minimize application downtime.

8. Monitoring and Observability

Integrate AWS CloudWatch for application and infrastructure monitoring.

Capture:

- Application logs.
- Container logs.
- CPU and memory metrics.
- Pod health.
- Deployment failures.

Provide useful commands and documentation for inspecting the cluster and debugging common problems.

9. Infrastructure Automation

Provide scripts and configuration for:

- Creating the EKS cluster.
- Configuring ECR.
- Deploying Kubernetes resources.
- Updating application versions.
- Running load tests.
- Cleaning up AWS resources.

Prefer reproducible infrastructure configuration over undocumented manual console operations.

In this implementation, Terraform lives in `infra/terraform/` and covers the VPC, EKS cluster, node group, RDS, ECR, IAM/OIDC roles, ALB controller IRSA role, and CloudWatch add-on. Helper scripts in `scripts/` handle kubeconfig, add-on installation, image builds, deployments, load tests, rollbacks, and cleanup. A `Makefile` exposes the common commands.

10. Security

Follow reasonable cloud security practices:

- Use IAM roles with least privilege.
- Use OIDC for GitHub Actions authentication.
- Do not commit credentials or secrets.
- Keep the database private.
- Restrict unnecessary public access.
- Use Kubernetes Secrets for sensitive configuration.
- Avoid exposing internal services directly.

11. Documentation and Deliverables

The repository must include a comprehensive README containing:

- Project overview.
- Architecture diagram.
- Technology stack.
- Infrastructure explanation.
- Repository structure.
- Local setup instructions.
- Docker build instructions.
- EKS cluster setup.
- Deployment instructions.
- CI/CD workflow explanation.
- Autoscaling demonstration.
- Rollout and rollback demonstration.
- Monitoring and debugging instructions.
- AWS cleanup instructions.
- Screenshots and actual execution evidence.

Actual execution evidence must be honest. If AWS resources cannot be created (for example, no credentials are available), document the local execution evidence and mark the AWS-dependent results as pending instead of fabricating them. The expected evidence commands are listed in `docs/EVIDENCE.md`.

12. Development Approach

Do not attempt to implement everything in one step.

Work in phases:

Phase 0: Since the repository started empty, build the small MatchPulse base application (frontend, backend, database schema) and verify it locally.

Phase 1: Inspect the application and understand its architecture (or, in this repository, review the Phase 0 code and its request flow).

Phase 2: Prepare Dockerfiles and verify local container execution.

Phase 3: Configure AWS ECR and EKS infrastructure.

Phase 4: Deploy the application using Kubernetes manifests.

Phase 5: Implement ingress, health checks, and autoscaling.

Phase 6: Configure GitHub Actions CI/CD.

Phase 7: Implement monitoring, test failure recovery, and demonstrate rollbacks.

Phase 8: Complete documentation and validate the entire deployment.

After each phase:

- Explain what was implemented.
- Explain why the implementation is necessary.
- List files created or modified.
- Provide commands to verify functionality.
- Identify any remaining issues before proceeding.

Do not silently skip failed steps or claim that infrastructure has been deployed when it has only been configured locally.

Important Constraints

- Keep the project intermediate in complexity.
- Avoid unnecessary microservices or distributed-system abstractions.
- Do not introduce service meshes, complex event-driven architectures, or custom Kubernetes operators.
- Do not overengineer the application itself.
- Prioritize understandable infrastructure and practical DevOps concepts.
- Keep AWS costs controlled.
- Make sure resources can be reliably cleaned up.
- Prefer working implementations over excessive abstractions.

Final Goal

The finished project should demonstrate that the developer can take an existing full-stack application, containerize it, deploy it on AWS EKS, automate deployments, configure autoscaling, monitor application health, and recover from deployment failures.

Every major engineering decision should be understandable and explainable in a technical interview.