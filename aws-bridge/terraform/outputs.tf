output "s3_dr_bucket_arn" {
  value = module.s3_dr.bucket_arn
}

output "kinesis_stream_arn" {
  value = module.telemetry_pipeline.kinesis_stream_arn
}

output "dynamodb_table_name" {
  value = module.telemetry_pipeline.dynamodb_table_name
}

output "iam_policy_arn" {
  value = module.iam_ssm.iam_policy_arn
}
