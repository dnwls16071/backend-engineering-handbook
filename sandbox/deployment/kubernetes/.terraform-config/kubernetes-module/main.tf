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
}

resource "aws_ecr_repository" "app" {
  name                 = local.name
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true # 승인된 DESTROY에서 실습 이미지까지 제거한다.
}

resource "aws_eks_cluster" "lab" {
  name     = local.name
  role_arn = var.cluster_role
  version  = "1.36"

  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = true
  }

  upgrade_policy {
    support_type = "STANDARD"
  }

  vpc_config {
    subnet_ids              = values(var.subnet_ids)
    security_group_ids      = [var.api_sg]
    endpoint_private_access = true
    endpoint_public_access  = true
    public_access_cidrs     = [var.operator_cidr]
  }
}

resource "aws_eks_node_group" "lab" {
  cluster_name    = aws_eks_cluster.lab.name
  version         = aws_eks_cluster.lab.version
  node_group_name = "${local.name}-arm64"
  node_role_arn   = var.node_role
  # 단일 AZ의 EBS를 노드 교체 후에도 다시 연결한다.
  subnet_ids     = [var.subnet_ids["ap-northeast-2a"]]
  instance_types = ["t4g.large"]
  ami_type       = "AL2023_ARM_64_STANDARD"
  capacity_type  = "ON_DEMAND"
  disk_size      = 20

  scaling_config {
    desired_size = 1
    min_size     = 1
    max_size     = 1
  }
}

# 단일 워커에서 HPA 지표 수집과 gp3 동적 프로비저닝을 실습한다.
resource "aws_eks_addon" "metrics" {
  cluster_name         = aws_eks_cluster.lab.name
  addon_name           = "metrics-server"
  addon_version        = "v0.9.2-eksbuild.1"
  configuration_values = jsonencode({ replicas = 1 })
  depends_on           = [aws_eks_node_group.lab]
}

resource "aws_eks_addon" "identity" {
  cluster_name  = aws_eks_cluster.lab.name
  addon_name    = "eks-pod-identity-agent"
  addon_version = "v1.4.1-eksbuild.3"
  depends_on    = [aws_eks_node_group.lab]
}

resource "aws_eks_addon" "ebs" {
  cluster_name         = aws_eks_cluster.lab.name
  addon_name           = "aws-ebs-csi-driver"
  addon_version        = "v1.70.0-eksbuild.1"
  configuration_values = jsonencode({ controller = { replicaCount = 1 } })
  pod_identity_association {
    service_account = "ebs-csi-controller-sa"
    role_arn        = var.ebs_role
  }

  depends_on = [aws_eks_addon.identity]
}

# 생성자인 infra 역할과 로컬 운영자는 관리 권한을 가진다. deploy는 RoleBinding으로 제한한다.
resource "aws_eks_access_entry" "operator" {
  cluster_name  = aws_eks_cluster.lab.name
  principal_arn = var.operator_arn
}

resource "aws_eks_access_policy_association" "operator" {
  cluster_name  = aws_eks_cluster.lab.name
  principal_arn = aws_eks_access_entry.operator.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  access_scope {
    type = "cluster"
  }
}

resource "aws_eks_access_entry" "jenkins" {
  cluster_name      = aws_eks_cluster.lab.name
  principal_arn     = var.deploy_role
  kubernetes_groups = ["kubernetes-lab:delivery"]
  type              = "STANDARD"
}
