variable "personal_account_id" {
  type        = string
  description = "Personal account ID from the bootstrap S3 inputs."
  sensitive   = true
  validation {
    condition     = can(regex("^[0-9]{12}$", var.personal_account_id))
    error_message = "Provide the verified 12-digit personal account ID."
  }
}

variable "operator_cidr" {
  type        = string
  description = "Single public IPv4 address for kubectl access."
  validation {
    condition     = can(cidrnetmask(var.operator_cidr)) && endswith(var.operator_cidr, "/32")
    error_message = "Only a single IPv4 /32 is permitted."
  }
}

variable "operator_arn" { type = string }
variable "subnet_ids" { type = map(string) }
variable "api_sg" { type = string }
variable "deploy_role" { type = string }
variable "cluster_role" { type = string }
variable "node_role" { type = string }
variable "ebs_role" { type = string }
