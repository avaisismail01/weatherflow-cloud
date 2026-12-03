# The transform step: a daily Glue PySpark job with its own least-privilege role.

# Uploads the PySpark script to S3, where Glue reads it from.
resource "aws_s3_object" "transform_script" {
  bucket      = aws_s3_bucket.data_lake.id
  key         = "scripts/transform_weather.py"
  source      = "${path.module}/../glue/transform_weather.py"
  source_hash = filemd5("${path.module}/../glue/transform_weather.py")
}

# Glue always writes to these two log groups. Creating them here lets us
# delete old logs after 14 days.
resource "aws_cloudwatch_log_group" "glue" {
  for_each = toset(["output", "error"])

  name              = "/aws-glue/jobs/${each.key}"
  retention_in_days = 14
}

# --- IAM role ---

data "aws_iam_policy_document" "glue_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["glue.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "transform" {
  name               = "${var.project_name}-transform-role"
  assume_role_policy = data.aws_iam_policy_document.glue_assume_role.json
}

# Reads raw data and its script, writes only processed data. It can't change raw/.
data "aws_iam_policy_document" "transform" {
  statement {
    sid       = "ListBucket"
    actions   = ["s3:ListBucket", "s3:GetBucketLocation"]
    resources = [aws_s3_bucket.data_lake.arn]
  }

  statement {
    sid     = "ReadRawAndScript"
    actions = ["s3:GetObject"]
    resources = [
      "${aws_s3_bucket.data_lake.arn}/raw/*",
      "${aws_s3_bucket.data_lake.arn}/scripts/*",
    ]
  }

  statement {
    sid     = "ReplaceProcessed"
    actions = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = [
      "${aws_s3_bucket.data_lake.arn}/processed/*",
      # Empty marker file that Spark may create for the folder.
      "${aws_s3_bucket.data_lake.arn}/processed_$folder$",
    ]
  }

  statement {
    sid       = "WriteLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = [for group in aws_cloudwatch_log_group.glue : "${group.arn}:*"]
  }
}

resource "aws_iam_role_policy" "transform" {
  name   = "read-raw-write-processed"
  role   = aws_iam_role.transform.id
  policy = data.aws_iam_policy_document.transform.json
}

# --- The job ---

resource "aws_glue_job" "transform" {
  name        = "${var.project_name}-transform"
  description = "Cleans raw weather JSON into Parquet partitioned by date."
  role_arn    = aws_iam_role.transform.arn

  # Cost limits: the smallest Spark setup, stopped after 10 minutes, no retries.
  glue_version      = "5.0"
  worker_type       = "G.1X"
  number_of_workers = 2
  timeout           = 10
  max_retries       = 0

  command {
    name            = "glueetl"
    python_version  = "3"
    script_location = "s3://${aws_s3_bucket.data_lake.bucket}/${aws_s3_object.transform_script.key}"
  }

  default_arguments = {
    "--DATA_LAKE_BUCKET" = aws_s3_bucket.data_lake.bucket
    "--job-language"     = "python"
  }

  depends_on = [aws_iam_role_policy.transform]
}

# Every day at 00:30 UTC, once the previous day is complete.
resource "aws_glue_trigger" "daily" {
  name              = "${var.project_name}-daily-transform"
  type              = "SCHEDULED"
  schedule          = "cron(30 0 * * ? *)"
  start_on_creation = true

  actions {
    job_name = aws_glue_job.transform.name
  }
}
