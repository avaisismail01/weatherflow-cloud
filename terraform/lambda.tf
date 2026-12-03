# The extract Lambda: its code, its log group and its least-privilege role.

locals {
  extract_function_name = "${var.project_name}-extract"
}

# Zips the Python code so it can be uploaded to AWS.
data "archive_file" "extract" {
  type        = "zip"
  source_file = "${path.module}/../lambda/extract_weather/handler.py"
  output_path = "${path.module}/build/extract_weather.zip"
}

# Logs are deleted after 14 days. Without this, AWS keeps them forever.
resource "aws_cloudwatch_log_group" "extract" {
  name              = "/aws/lambda/${local.extract_function_name}"
  retention_in_days = 14
}

# --- IAM role: the Lambda's permission badge ---

# Who may wear the badge: only the Lambda service.
data "aws_iam_policy_document" "lambda_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "extract" {
  name               = "${local.extract_function_name}-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

# What the badge allows: write files under raw/ and write its own logs.
# It can't read, delete, or touch anything else in the account.
data "aws_iam_policy_document" "extract" {
  statement {
    sid       = "WriteRawFiles"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.data_lake.arn}/raw/*"]
  }

  statement {
    sid       = "WriteOwnLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.extract.arn}:*"]
  }
}

resource "aws_iam_role_policy" "extract" {
  name   = "write-raw-and-logs"
  role   = aws_iam_role.extract.id
  policy = data.aws_iam_policy_document.extract.json
}

# --- The function ---

resource "aws_lambda_function" "extract" {
  function_name = local.extract_function_name
  description   = "Fetches current weather from Open-Meteo and saves raw JSON to S3."
  role          = aws_iam_role.extract.arn

  runtime       = "python3.13"
  architectures = ["arm64"] # cheaper than x86_64
  handler       = "handler.lambda_handler"
  timeout       = 60
  memory_size   = 128

  filename         = data.archive_file.extract.output_path
  source_code_hash = data.archive_file.extract.output_base64sha256

  environment {
    variables = {
      DATA_LAKE_BUCKET = aws_s3_bucket.data_lake.bucket
    }
  }

  # Permissions and the log group must exist before the first run.
  depends_on = [
    aws_iam_role_policy.extract,
    aws_cloudwatch_log_group.extract,
  ]
}
