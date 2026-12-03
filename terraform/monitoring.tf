# Sends an email when the pipeline breaks.
#
#   Lambda fails          -> CloudWatch alarm  -> SNS topic -> email
#   Lambda stops running  -> CloudWatch alarm  -> SNS topic -> email
#   Glue job fails        -> EventBridge rule  -> SNS topic -> email

# SNS is the mailing list: everything sent to the topic goes to your email.
resource "aws_sns_topic" "alerts" {
  name = "${var.project_name}-alerts"
}

# AWS first sends a "confirm subscription" email. No alerts arrive until you confirm it.
resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# --- Lambda alarms ---

resource "aws_cloudwatch_metric_alarm" "extract_errors" {
  alarm_name        = "${local.extract_function_name}-errors"
  alarm_description = "The weather extract Lambda failed at least once in the last hour."

  namespace   = "AWS/Lambda"
  metric_name = "Errors"
  dimensions  = { FunctionName = aws_lambda_function.extract.function_name }

  statistic           = "Sum"
  period              = 3600
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]
}

# A pipeline that silently stops produces no errors, so "no runs" needs its own alarm.
resource "aws_cloudwatch_metric_alarm" "extract_not_running" {
  alarm_name        = "${local.extract_function_name}-not-running"
  alarm_description = "The weather extract Lambda has not run for 3 hours."

  namespace   = "AWS/Lambda"
  metric_name = "Invocations"
  dimensions  = { FunctionName = aws_lambda_function.extract.function_name }

  statistic           = "Sum"
  period              = 3600
  evaluation_periods  = 3
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  treat_missing_data  = "breaching" # no data means it did not run

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]
}

# --- Glue failures ---

resource "aws_cloudwatch_event_rule" "transform_failed" {
  name        = "${var.project_name}-transform-failed"
  description = "Catches failed or timed-out runs of the Glue transform job."

  event_pattern = jsonencode({
    source        = ["aws.glue"]
    "detail-type" = ["Glue Job State Change"]
    detail = {
      jobName = [aws_glue_job.transform.name]
      state   = ["FAILED", "TIMEOUT"]
    }
  })
}

resource "aws_cloudwatch_event_target" "transform_failed" {
  rule = aws_cloudwatch_event_rule.transform_failed.name
  arn  = aws_sns_topic.alerts.arn

  # Turns the raw JSON event into a readable sentence.
  input_transformer {
    input_paths = {
      job   = "$.detail.jobName"
      state = "$.detail.state"
      run   = "$.detail.jobRunId"
    }
    input_template = "\"Glue job <job> ended with state <state>. Run ID: <run>\""
  }
}

# --- Who may send to the topic: only our alarms and our Glue rule ---

data "aws_iam_policy_document" "alerts_topic" {
  statement {
    sid       = "AllowAlarms"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alerts.arn]

    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com"]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values = [
        aws_cloudwatch_metric_alarm.extract_errors.arn,
        aws_cloudwatch_metric_alarm.extract_not_running.arn,
      ]
    }
  }

  statement {
    sid       = "AllowGlueFailureRule"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alerts.arn]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_cloudwatch_event_rule.transform_failed.arn]
    }
  }
}

resource "aws_sns_topic_policy" "alerts" {
  arn    = aws_sns_topic.alerts.arn
  policy = data.aws_iam_policy_document.alerts_topic.json
}
