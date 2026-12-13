resource "random_password" "db" {
  length           = 24
  special          = true
  override_special = "!#%*()-_=+[]{}"

  # Never write this value to disk as plain text outside Terraform state.
  # scripts/create-secret.sh reads it from `terraform output` and puts it
  # directly into a Kubernetes Secret.
}

resource "aws_db_subnet_group" "this" {
  name       = "${local.name}-db"
  subnet_ids = module.vpc.private_subnets
  tags       = local.tags
}

resource "aws_security_group" "rds" {
  name        = "${local.name}-rds"
  description = "Allow PostgreSQL traffic from EKS worker nodes only"
  vpc_id      = module.vpc.vpc_id

  ingress {
    description     = "PostgreSQL from EKS node security group"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [module.eks.node_security_group_id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = local.tags
}

resource "aws_db_instance" "this" {
  identifier = "${local.name}-db"

  engine         = "postgres"
  engine_version = "16"
  instance_class = var.db_instance_class

  allocated_storage = var.db_allocated_storage
  storage_type      = "gp3"
  storage_encrypted = true

  db_name  = "matchpulse"
  username = "matchpulse"
  password = random_password.db.result
  port     = 5432

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.rds.id]

  # Private database: no public endpoint, reachable only from the VPC.
  publicly_accessible = false
  multi_az            = false

  backup_retention_period = 1
  apply_immediately       = true
  skip_final_snapshot     = true # easy/cheap cleanup for a learning project
  deletion_protection     = false

  auto_minor_version_upgrade = true

  tags = local.tags
}
