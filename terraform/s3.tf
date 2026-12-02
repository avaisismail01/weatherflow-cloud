# The data lake: one S3 bucket with three areas (prefixes):
#   raw/             JSON exactly as the Open-Meteo API returns it (written by Lambda)
#   processed/       cleaned Parquet, partitioned by date (written by Glue)
#   athena-results/  query results Athena saves

# Looks up your 12-digit account ID, so the bucket name is unique worldwide.
data "aws_caller_identity" "current" {}

locals {
  bucket_name = "${var.project_name}-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket" "data_lake" {
  bucket = local.bucket_name

  # Lets `terraform destroy` delete the bucket even when it has files in it.
  # Fine for a portfolio project; never do this for real company data.
  force_destroy = true
}

# Nobody on the internet can read the bucket, even by mistake.
resource "aws_s3_bucket_public_access_block" "data_lake" {
  bucket = aws_s3_bucket.data_lake.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Every file is encrypted at rest with AWS-managed keys (free).
resource "aws_s3_bucket_server_side_encryption_configuration" "data_lake" {
  bucket = aws_s3_bucket.data_lake.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Housekeeping so old files don't pile up and cost money.
resource "aws_s3_bucket_lifecycle_configuration" "data_lake" {
  bucket = aws_s3_bucket.data_lake.id

  rule {
    id     = "expire-athena-results"
    status = "Enabled"

    filter {
      prefix = "athena-results/"
    }

    expiration {
      days = 7
    }
  }

  rule {
    id     = "abort-incomplete-uploads"
    status = "Enabled"

    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }
}
