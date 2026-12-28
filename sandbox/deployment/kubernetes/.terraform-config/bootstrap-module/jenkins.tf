locals {
  jenkins_dir = "${path.module}/../../.jenkins"
  repository  = "${data.aws_caller_identity.operator.account_id}.dkr.ecr.ap-northeast-2.amazonaws.com/${local.name}"
  agents      = { infra = "t4g.medium", deploy = "t4g.large" }
}

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-arm64"
}

resource "aws_security_group" "controller" {
  name   = "${local.name}-controller"
  vpc_id = aws_vpc.lab.id
  ingress {
    protocol        = "tcp"
    from_port       = 8080
    to_port         = 8080
    security_groups = [aws_security_group.agents.id]
  }
  egress {
    protocol    = "tcp"
    from_port   = 443
    to_port     = 443
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "agents" {
  name   = "${local.name}-agents"
  vpc_id = aws_vpc.lab.id
  egress {
    protocol    = "tcp"
    from_port   = 443
    to_port     = 443
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    protocol    = "tcp"
    from_port   = 8080
    to_port     = 8080
    cidr_blocks = [aws_vpc.lab.cidr_block]
  }
}

# 컨트롤 플레인 ENI에 추가한다. infra Job에는 보안 그룹 수정 권한을 주지 않는다.
resource "aws_security_group" "eks_api" {
  name   = "${local.name}-api"
  vpc_id = aws_vpc.lab.id
  ingress {
    protocol        = "tcp"
    from_port       = 443
    to_port         = 443
    security_groups = [aws_security_group.agents.id]
  }
}

resource "aws_instance" "controller" {
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = "t4g.medium"
  subnet_id              = aws_subnet.public["ap-northeast-2a"].id
  vpc_security_group_ids = [aws_security_group.controller.id]
  iam_instance_profile   = aws_iam_instance_profile.jenkins["controller"].name
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }
  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = 24
  }
  user_data_replace_on_change = true
  user_data = templatefile("${path.module}/controller.tftpl", {
    dockerfile = filebase64("${local.jenkins_dir}/Dockerfile")
    plugins    = filebase64("${local.jenkins_dir}/plugins.txt")
    agent      = filebase64("${local.jenkins_dir}/agent.groovy")
    bucket     = aws_s3_bucket.state.id
  })
  tags       = { Name = "${local.name}-controller" }
  depends_on = [aws_route_table_association.public, aws_iam_role_policy.controller, aws_iam_role_policy_attachment.ssm, aws_s3_bucket_versioning.state]
}

resource "aws_instance" "agent" {
  for_each               = local.agents
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = each.value
  subnet_id              = aws_subnet.public["ap-northeast-2a"].id
  vpc_security_group_ids = [aws_security_group.agents.id]
  iam_instance_profile   = aws_iam_instance_profile.jenkins[each.key].name
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }
  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = each.key == "deploy" ? 40 : 16
  }
  user_data_replace_on_change = true
  user_data = templatefile("${path.module}/agent.tftpl", {
    label         = each.key
    controller    = aws_instance.controller.private_ip
    controller_id = aws_instance.controller.id
    bucket        = aws_s3_bucket.state.id
    repository    = local.repository
    cluster       = local.name
    region        = "ap-northeast-2"
  })
  tags       = { Name = "${local.name}-${each.key}" }
  depends_on = [aws_iam_role_policy.agent, aws_iam_role_policy.infra, aws_iam_role_policy.deploy, aws_s3_object.inputs]
}
