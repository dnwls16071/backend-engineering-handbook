terraform {
  required_version = ">= 1.6, < 2.0"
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

resource "aws_ecr_repository" "app" {
  name                 = local.name
  image_tag_mutability = "IMMUTABLE"
  force_delete         = false
}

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

resource "aws_eks_cluster" "lab" {
  name     = local.name
  role_arn = aws_iam_role.eks["cluster"].arn
  version  = "1.36"

  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = true
  }

  upgrade_policy {
    support_type = "STANDARD"
  }

  vpc_config {
    subnet_ids              = [for subnet in aws_subnet.public : subnet.id]
    endpoint_private_access = true
    endpoint_public_access  = true
    public_access_cidrs     = [var.operator_cidr]
  }

  depends_on = [aws_iam_role_policy_attachment.cluster, aws_route_table_association.public]
}

resource "aws_eks_node_group" "lab" {
  cluster_name    = aws_eks_cluster.lab.name
  version         = aws_eks_cluster.lab.version
  node_group_name = "${local.name}-arm64"
  node_role_arn   = aws_iam_role.eks["node"].arn
  # 단일 AZ의 EBS를 노드 교체 후에도 다시 연결한다.
  subnet_ids     = [aws_subnet.public["ap-northeast-2a"].id]
  instance_types = ["t4g.large"]
  ami_type       = "AL2023_ARM_64_STANDARD"
  capacity_type  = "ON_DEMAND"
  disk_size      = 20

  scaling_config {
    desired_size = 1
    min_size     = 1
    max_size     = 1
  }

  depends_on = [aws_iam_role_policy_attachment.node]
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
          "aws:RequestTag/eks-cluster-name"           = aws_eks_cluster.lab.name
        }
      }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ebs" {
  role       = aws_iam_role.ebs.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEBSCSIDriverPolicyV2"
}

resource "aws_eks_addon" "ebs" {
  cluster_name         = aws_eks_cluster.lab.name
  addon_name           = "aws-ebs-csi-driver"
  addon_version        = "v1.70.0-eksbuild.1"
  configuration_values = jsonencode({ controller = { replicaCount = 1 } })
  pod_identity_association {
    service_account = "ebs-csi-controller-sa"
    role_arn        = aws_iam_role.ebs.arn
  }

  depends_on = [aws_eks_addon.identity, aws_iam_role_policy_attachment.ebs]
}

# Controller와 단일 빌드 에이전트가 이 실습 전용 인스턴스를 공유한다.
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-arm64"
}

resource "aws_iam_role" "jenkins" {
  name = "${local.name}-jenkins"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.jenkins.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "delivery" {
  name = "publish-and-deploy"
  role = aws_iam_role.jenkins.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "eks:DescribeCluster"
        Resource = aws_eks_cluster.lab.arn
      },
      {
        Effect   = "Allow"
        Action   = "ecr:GetAuthorizationToken"
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:DescribeImages",
          "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage"
        ]
        Resource = aws_ecr_repository.app.arn
      }
    ]
  })
}

resource "aws_iam_instance_profile" "jenkins" {
  name = aws_iam_role.jenkins.name
  role = aws_iam_role.jenkins.name
}

# IAM 인증과 Kubernetes 권한을 분리한다. 실제 권한은 bootstrap.yaml에서 부여한다.
resource "aws_eks_access_entry" "jenkins" {
  cluster_name      = aws_eks_cluster.lab.name
  principal_arn     = aws_iam_role.jenkins.arn
  kubernetes_groups = ["kubernetes-lab:delivery"]
  type              = "STANDARD"
}

resource "aws_security_group" "jenkins" {
  name   = aws_iam_role.jenkins.name
  vpc_id = aws_vpc.lab.id
  # 수신 규칙 없음. 관리 접속은 SSM, 변경 감지는 Git 폴링을 사용한다.
  egress {
    protocol    = "tcp"
    from_port   = 443
    to_port     = 443
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_vpc_security_group_ingress_rule" "jenkins_api" {
  security_group_id            = aws_eks_cluster.lab.vpc_config[0].cluster_security_group_id
  referenced_security_group_id = aws_security_group.jenkins.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

locals {
  jenkins_dir = "${path.module}/../../.jenkins"
}

resource "aws_instance" "jenkins" {
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = "t4g.large"
  subnet_id              = aws_subnet.public["ap-northeast-2a"].id
  vpc_security_group_ids = [aws_security_group.jenkins.id]
  iam_instance_profile   = aws_iam_instance_profile.jenkins.name

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }
  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = 40
  }

  user_data_replace_on_change = true
  user_data = templatefile("${path.module}/bootstrap.tftpl", {
    dockerfile = filebase64("${local.jenkins_dir}/Dockerfile")
    plugins    = filebase64("${local.jenkins_dir}/plugins.txt")
    agent      = filebase64("${local.jenkins_dir}/agent.groovy")
    cluster    = aws_eks_cluster.lab.name
    repository = aws_ecr_repository.app.repository_url
    region     = "ap-northeast-2"
  })
  tags = { Name = aws_iam_role.jenkins.name }

  depends_on = [
    aws_route_table_association.public, aws_iam_role_policy_attachment.ssm,
    aws_iam_role_policy.delivery, aws_eks_access_entry.jenkins, aws_vpc_security_group_ingress_rule.jenkins_api
  ]
}

output "repository_url" {
  value = aws_ecr_repository.app.repository_url
}

output "jenkins_instance_id" {
  value = aws_instance.jenkins.id
}
