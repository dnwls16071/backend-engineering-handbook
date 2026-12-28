locals {
  cluster_arn    = "arn:aws:eks:ap-northeast-2:${data.aws_caller_identity.operator.account_id}:cluster/${local.name}"
  repository_arn = "arn:aws:ecr:ap-northeast-2:${data.aws_caller_identity.operator.account_id}:repository/${local.name}"
}

resource "aws_iam_role" "jenkins" {
  for_each = toset(["controller", "infra", "deploy"])
  name     = "${local.name}-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_instance_profile" "jenkins" {
  for_each = aws_iam_role.jenkins
  name     = each.value.name
  role     = each.value.name
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.jenkins["controller"].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# 에이전트 등록 키는 Terraform을 거치지 않는다. 각 에이전트는 자기 키만 읽는다.
resource "aws_iam_role_policy" "controller" {
  name = "register-agents"
  role = aws_iam_role.jenkins["controller"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "s3:PutObject"
      Resource = "${aws_s3_bucket.state.arn}/agents/*"
    }]
  })
}

resource "aws_iam_role_policy" "agent" {
  for_each = local.agents
  name     = "connect-to-controller"
  role     = aws_iam_role.jenkins[each.key].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "s3:GetObject"
      Resource = "${aws_s3_bucket.state.arn}/agents/${aws_instance.controller.id}/${each.key}"
    }]
  })
}

resource "aws_iam_role_policy" "deploy" {
  name = "publish-and-deploy"
  role = aws_iam_role.jenkins["deploy"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "eks:DescribeCluster"
        Resource = local.cluster_arn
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
        Resource = local.repository_arn
      }
    ]
  })
}

resource "aws_iam_role_policy" "infra" {
  name = "manage-eks-lab"
  role = aws_iam_role.jenkins["infra"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = aws_s3_bucket.state.arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "${aws_s3_bucket.state.arn}/dev/ready"
      },
      {
        Effect   = "Allow"
        Action   = "s3:GetObject"
        Resource = "${aws_s3_bucket.state.arn}/dev/infra.tfvars.json"
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = "${aws_s3_bucket.state.arn}/dev/kubernetes.tfstate"
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "${aws_s3_bucket.state.arn}/dev/kubernetes.tfstate.tflock"
      },
      {
        Effect = "Allow"
        Action = [
          "eks:DescribeAddonVersions", "eks:DescribeAddonConfiguration", "eks:DescribeClusterVersions",
          "ec2:DescribeVolumes", "ecr:DescribeRepositories"
        ]
        Resource = "*"
      },
      {
        Effect    = "Allow"
        Action    = "eks:CreateCluster"
        Resource  = "*"
        Condition = { StringEquals = { "aws:RequestTag/Project" = local.name, "aws:RequestedRegion" = "ap-northeast-2" } }
      },
      {
        Effect = "Allow"
        Action = [
          "eks:DescribeCluster", "eks:DeleteCluster", "eks:UpdateCluster*",
          "eks:CreateNodegroup", "eks:CreateAddon", "eks:CreateAccessEntry", "eks:CreatePodIdentityAssociation",
          "eks:List*", "eks:DescribeUpdate", "eks:TagResource", "eks:UntagResource"
        ]
        Resource = local.cluster_arn
      },
      {
        Effect = "Allow"
        Action = [
          "eks:*Nodegroup*", "eks:*Addon*", "eks:*AccessEntry", "eks:*AccessPolicy", "eks:List*",
          "eks:*PodIdentityAssociation", "eks:DescribeUpdate", "eks:TagResource", "eks:UntagResource"
        ]
        Resource = [for kind in ["nodegroup", "addon", "access-entry", "podidentityassociation"] :
        "${replace(local.cluster_arn, ":cluster/", ":${kind}/")}/*"]
      },
      {
        Effect = "Allow"
        Action = [
          "ecr:CreateRepository", "ecr:DeleteRepository", "ecr:ListTagsForResource", "ecr:TagResource",
          "ecr:UntagResource", "ecr:PutImageTagMutability", "ecr:PutImageScanningConfiguration"
        ]
        Resource = local.repository_arn
      },
      {
        Effect   = "Allow"
        Action   = ["iam:PassRole", "iam:GetRole"]
        Resource = [aws_iam_role.eks["cluster"].arn, aws_iam_role.eks["node"].arn, aws_iam_role.ebs.arn]
      },
      {
        Effect    = "Allow"
        Action    = "iam:CreateServiceLinkedRole"
        Resource  = "*"
        Condition = { StringEquals = { "iam:AWSServiceName" = ["eks.amazonaws.com", "eks-nodegroup.amazonaws.com", "autoscaling.amazonaws.com"] } }
      }
    ]
  })
}
