terraform {
  required_version = ">= 1.10, < 2.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.75.0"
    }
  }
}

provider "aws" {
  profile             = "personal"
  region              = "ap-northeast-2"
  allowed_account_ids = [var.personal_account_id]

  default_tags {
    tags = {
      Project   = local.name
      ManagedBy = "Terraform"
      Purpose   = "personal-lab"
    }
  }
}

locals {
  name = "kubernetes-lab"
  subnets = {
    "ap-northeast-2a" = "10.72.1.0/24"
    "ap-northeast-2c" = "10.72.2.0/24"
  }
}

resource "aws_vpc" "lab" {
  cidr_block           = "10.72.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = local.name }
}

resource "aws_internet_gateway" "lab" {
  vpc_id = aws_vpc.lab.id
  tags   = { Name = local.name }
}

resource "aws_subnet" "public" {
  for_each = local.subnets

  vpc_id                  = aws_vpc.lab.id
  availability_zone       = each.key
  cidr_block              = each.value
  map_public_ip_on_launch = true
  tags                    = { Name = "${local.name}-${each.key}" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.lab.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.lab.id
  }
  tags = { Name = "${local.name}-public" }
}

resource "aws_route_table_association" "public" {
  for_each       = aws_subnet.public
  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

# 에이전트는 고정된 역할만 EKS에 전달할 수 있다.
resource "aws_iam_role" "eks" {
  for_each = { cluster = "eks.amazonaws.com", node = "ec2.amazonaws.com" }
  name     = "${local.name}-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = each.value }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "cluster" {
  role       = aws_iam_role.eks["cluster"].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

resource "aws_iam_role_policy_attachment" "node" {
  for_each = toset([
    "AmazonEKSWorkerNodePolicy",
    "AmazonEC2ContainerRegistryPullOnly",
    "AmazonEKS_CNI_Policy"
  ])
  role       = aws_iam_role.eks["node"].name
  policy_arn = "arn:aws:iam::aws:policy/${each.key}"
}

resource "aws_iam_role" "ebs" {
  name = "${local.name}-ebs-csi"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "pods.eks.amazonaws.com" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
      Condition = {
        StringEquals = {
          "aws:RequestTag/kubernetes-namespace"       = "kube-system"
          "aws:RequestTag/kubernetes-service-account" = "ebs-csi-controller-sa"
          "aws:RequestTag/eks-cluster-name"           = local.name
        }
      }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ebs" {
  role       = aws_iam_role.ebs.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEBSCSIDriverPolicyV2"
}

data "aws_caller_identity" "operator" {}

resource "aws_s3_bucket" "state" {
  bucket_prefix = "kubernetes-lab-"
  force_destroy = false
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_object" "inputs" {
  bucket = aws_s3_bucket.state.id
  key    = "dev/infra.tfvars.json"
  content = jsonencode({
    personal_account_id = var.personal_account_id
    operator_cidr       = var.operator_cidr
    operator_arn        = data.aws_caller_identity.operator.arn
    subnet_ids          = { for az, subnet in aws_subnet.public : az => subnet.id }
    api_sg              = aws_security_group.eks_api.id
    deploy_role         = aws_iam_role.jenkins["deploy"].arn
    cluster_role        = aws_iam_role.eks["cluster"].arn
    node_role           = aws_iam_role.eks["node"].arn
    ebs_role            = aws_iam_role.ebs.arn
  })
  server_side_encryption = "AES256"
  depends_on             = [aws_s3_bucket_versioning.state]
  lifecycle {
    precondition {
      condition     = can(regex("^arn:aws:iam::[0-9]{12}:user/", data.aws_caller_identity.operator.arn))
      error_message = "Use the dedicated personal IAM user profile for EKS operator access."
    }
  }
}
