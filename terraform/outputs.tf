output "data_lake_bucket" {
  description = "Name of the S3 data lake bucket."
  value       = aws_s3_bucket.data_lake.bucket
}

output "extract_function" {
  description = "Name of the extract Lambda function."
  value       = aws_lambda_function.extract.function_name
}

output "transform_job" {
  description = "Name of the Glue transform job."
  value       = aws_glue_job.transform.name
}
