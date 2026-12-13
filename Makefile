SHELL := /usr/bin/env bash
TF_DIR := infra/terraform
NAMESPACE := matchpulse
TAG ?= latest

.PHONY: help local-up local-down test build fmt tf-init tf-plan tf-apply \
	kubeconfig addons secret image-push deploy verify loadtest rollback \
	port-forward destroy

help:
	@echo "MatchPulse — common commands"
	@echo ""
	@echo "  Local development"
	@echo "    make local-up          Start PostgreSQL + backend + frontend with Docker Compose"
	@echo "    make local-down        Stop the local stack and delete its data"
	@echo "    make test              Run backend tests and build the frontend"
	@echo "    make build             Build backend and frontend locally"
	@echo ""
	@echo "  AWS infrastructure"
	@echo "    make tf-init           terraform init"
	@echo "    make tf-plan           terraform plan"
	@echo "    make tf-apply          Create VPC, EKS, RDS, ECR and IAM roles"
	@echo "    make kubeconfig        Configure kubectl for the new cluster"
	@echo "    make addons            Install ALB controller + metrics-server"
	@echo "    make destroy           Delete Kubernetes resources and terraform destroy"
	@echo ""
	@echo "  Deployment"
	@echo "    make secret            Create the RDS-backed Kubernetes Secret"
	@echo "    make image-push        Build and push images to ECR (TAG=...)"
	@echo "    make deploy            Apply manifests and roll out TAG (default: latest)"
	@echo "    make verify            Check the app through the ALB"
	@echo "    make loadtest          Generate traffic and watch the HPA"
	@echo "    make rollback          Undo the last deployment (all|backend|frontend)"
	@echo "    make port-forward      Access the app without the ALB (localhost:8081)"

local-up:
	docker compose up --build -d

local-down:
	docker compose down -v

test:
	cd backend && npm test
	cd frontend && npm run build

build:
	cd backend && npm run build
	cd frontend && npm run build

fmt:
	terraform -chdir=$(TF_DIR) fmt -recursive
	cd backend && npm run typecheck
	cd frontend && npm run typecheck

tf-init:
	terraform -chdir=$(TF_DIR) init

tf-plan:
	terraform -chdir=$(TF_DIR) plan

tf-apply:
	terraform -chdir=$(TF_DIR) apply

kubeconfig:
	./scripts/kubeconfig.sh

addons:
	./scripts/install-addons.sh

secret:
	./scripts/create-secret.sh

image-push:
	TAG=$(TAG) ./scripts/build-push.sh

deploy:
	TAG=$(TAG) ./scripts/deploy.sh

verify:
	./scripts/verify.sh

loadtest:
	./scripts/loadtest.sh

rollback:
	./scripts/rollback.sh

port-forward:
	./scripts/port-forward.sh

destroy:
	./scripts/cleanup.sh
