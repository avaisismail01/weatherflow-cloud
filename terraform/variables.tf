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
