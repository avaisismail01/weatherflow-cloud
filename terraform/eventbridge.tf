# The alarm clock: runs the extract Lambda every hour, at 5 minutes past (UTC).

resource "aws_cloudwatch_event_rule" "hourly" {
  name                = "${var.project_name}-hourly-extract"
  description         = "Runs the weather extract Lambda every hour."
  schedule_expression = "cron(5 * * * ? *)"
}

resource "aws_cloudwatch_event_target" "extract" {
  rule = aws_cloudwatch_event_rule.hourly.name
  arn  = aws_lambda_function.extract.arn
}

# Lets this one EventBridge rule, and nothing else, start the Lambda.
resource "aws_lambda_permission" "eventbridge" {
  statement_id  = "AllowHourlyRule"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.extract.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.hourly.arn
}
