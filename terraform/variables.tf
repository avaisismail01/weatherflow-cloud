variable "aws_region" {
  description = "AWS region for all resources."
  type        = string
  default     = "eu-central-1"
}

variable "project_name" {
  description = "Short name used in resource names and tags."
  type        = string
  default     = "weatherflow-cloud"
}

# No default on purpose: your email stays in terraform.tfvars, which git ignores.
variable "alert_email" {
  description = "Email address that receives failure alerts."
  type        = string
}
