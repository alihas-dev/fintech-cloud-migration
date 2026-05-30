# =============================================================
# FinTech Cloud Migration — AWS Infrastructure
# Terraform: EKS, VPC, EC2, S3, Lambda, IAM
# =============================================================

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    bucket         = "fintech-terraform-state"
    key            = "aws/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "fintech-terraform-lock"
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "fintech-cloud-migration"
      Environment = var.environment
      ManagedBy   = "Terraform"
      Team        = "Platform-Engineering"
    }
  }
}

# ─────────────────────────────────────────
# VPC — Multi-AZ Networking
# ─────────────────────────────────────────
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 5.0"

  name = "${var.project_name}-vpc"
  cidr = var.vpc_cidr

  azs             = var.availability_zones
  private_subnets = var.private_subnet_cidrs
  public_subnets  = var.public_subnet_cidrs

  enable_nat_gateway     = true
  single_nat_gateway     = false
  one_nat_gateway_per_az = true

  enable_dns_hostnames = true
  enable_dns_support   = true

  # EKS required tags
  public_subnet_tags = {
    "kubernetes.io/role/elb"                          = 1
    "kubernetes.io/cluster/${var.cluster_name}"       = "shared"
  }

  private_subnet_tags = {
    "kubernetes.io/role/internal-elb"                 = 1
    "kubernetes.io/cluster/${var.cluster_name}"       = "shared"
  }
}

# ─────────────────────────────────────────
# EKS — Managed Kubernetes Cluster
# ─────────────────────────────────────────
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 20.0"

  cluster_name    = var.cluster_name
  cluster_version = var.k8s_version

  vpc_id                         = module.vpc.vpc_id
  subnet_ids                     = module.vpc.private_subnets
  cluster_endpoint_public_access = true

  # OIDC for service accounts (IRSA)
  enable_irsa = true

  # Managed node groups
  eks_managed_node_groups = {
    general = {
      name           = "general-workers"
      instance_types = ["m5.xlarge"]
      min_size       = 2
      max_size       = 10
      desired_size   = 3

      labels = {
        role = "general"
      }
    }

    fintech_critical = {
      name           = "fintech-critical"
      instance_types = ["c5.2xlarge"]
      min_size       = 2
      max_size       = 6
      desired_size   = 2

      taints = [{
        key    = "workload"
        value  = "fintech-critical"
        effect = "NO_SCHEDULE"
      }]

      labels = {
        role = "fintech-critical"
      }
    }
  }

  # Cluster addons
  cluster_addons = {
    coredns                = { most_recent = true }
    kube-proxy             = { most_recent = true }
    vpc-cni                = { most_recent = true }
    aws-ebs-csi-driver     = { most_recent = true }
  }
}

# ─────────────────────────────────────────
# S3 — Application & Terraform State
# ─────────────────────────────────────────
resource "aws_s3_bucket" "fintech_app_storage" {
  bucket = "${var.project_name}-app-storage-${var.environment}"
}

resource "aws_s3_bucket_versioning" "app_storage_versioning" {
  bucket = aws_s3_bucket.fintech_app_storage.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "app_storage_encryption" {
  bucket = aws_s3_bucket.fintech_app_storage.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "app_storage_block" {
  bucket                  = aws_s3_bucket.fintech_app_storage.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ─────────────────────────────────────────
# Lambda — Serverless Event Processing
# ─────────────────────────────────────────
resource "aws_lambda_function" "fintech_event_processor" {
  function_name = "${var.project_name}-event-processor"
  role          = aws_iam_role.lambda_role.arn
  handler       = "handler.lambda_handler"
  runtime       = "python3.11"
  timeout       = 30
  memory_size   = 256

  filename         = "${path.module}/../../scripts/lambda/event_processor.zip"
  source_code_hash = filebase64sha256("${path.module}/../../scripts/lambda/event_processor.zip")

  environment {
    variables = {
      ENVIRONMENT    = var.environment
      S3_BUCKET      = aws_s3_bucket.fintech_app_storage.bucket
      LOG_LEVEL      = "INFO"
    }
  }

  tracing_config {
    mode = "Active"
  }
}

# ─────────────────────────────────────────
# IAM — Roles & Policies
# ─────────────────────────────────────────
resource "aws_iam_role" "lambda_role" {
  name = "${var.project_name}-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "lambda_basic" {
  role       = aws_iam_role.lambda_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "lambda_s3_policy" {
  name = "${var.project_name}-lambda-s3-policy"
  role = aws_iam_role.lambda_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
      Resource = "${aws_s3_bucket.fintech_app_storage.arn}/*"
    }]
  })
}

# ─────────────────────────────────────────
# Outputs
# ─────────────────────────────────────────
output "cluster_name" {
  description = "EKS Cluster Name"
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "EKS Cluster Endpoint"
  value       = module.eks.cluster_endpoint
  sensitive   = true
}

output "vpc_id" {
  description = "VPC ID"
  value       = module.vpc.vpc_id
}

output "s3_bucket_name" {
  description = "App Storage Bucket"
  value       = aws_s3_bucket.fintech_app_storage.bucket
}
