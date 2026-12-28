output "jenkins_instance_id" {
  value = aws_instance.controller.id
}

output "state_bucket" {
  value = aws_s3_bucket.state.id
}

output "repository_url" {
  value = local.repository
}
