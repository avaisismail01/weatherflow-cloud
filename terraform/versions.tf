# Which Terraform and which AWS provider (plugin) versions this code needs.
terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }

    # Zips the Lambda code.
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }
}

# The AWS provider uses the login from `aws login` on your laptop.
provider "aws" {
  region = var.aws_region

  # These tags are added to every resource, so you can always see
  # in the AWS console what belongs to this project.
  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "terraform"
    }
  }
}
