# ==============================================================================
# Modular "AWS-Ready" Hybrid Cloud Bridge (Terraform + LocalStack / AWS)
# Modules:
#   - s3_dr:              Encrypted S3 DR bucket + 7d/30d/90d Glacier lifecycle
#   - telemetry_pipeline: Kinesis Data Stream + DynamoDB PAY_PER_REQUEST table
#   - iam_ssm:            $0 SSM Parameter Store config + Least-Privilege IAM
# ==============================================================================

terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region                      = var.aws_region
  access_key                  = var.use_localstack ? "test" : null
  secret_key                  = var.use_localstack ? "test" : null
  s3_use_path_style           = var.use_localstack
  skip_credentials_validation = var.use_localstack
  skip_metadata_api_check     = var.use_localstack
  skip_requesting_account_id  = var.use_localstack

  dynamic "endpoints" {
    for_each = var.use_localstack ? [1] : []
    content {
      s3             = "http://localhost:4566"
      kinesis        = "http://localhost:4566"
      dynamodb       = "http://localhost:4566"
      iam            = "http://localhost:4566"
      sts            = "http://localhost:4566"
      ssm            = "http://localhost:4566"
      cloudwatch     = "http://localhost:4566"
      cloudwatchlogs = "http://localhost:4566"
    }
  }
}

module "s3_dr" {
  source         = "./modules/s3_dr"
  dr_bucket_name = var.dr_bucket_name
}

module "telemetry_pipeline" {
  source              = "./modules/telemetry_pipeline"
  kinesis_stream_name = var.kinesis_stream_name
  dynamodb_table_name = var.dynamodb_table_name
}

module "iam_ssm" {
  source              = "./modules/iam_ssm"
  s3_dr_bucket_arn    = module.s3_dr.bucket_arn
  kinesis_stream_arn  = module.telemetry_pipeline.kinesis_stream_arn
  dynamodb_table_arn  = module.telemetry_pipeline.dynamodb_table_arn
  kinesis_stream_name = var.kinesis_stream_name
  dynamodb_table_name = var.dynamodb_table_name
}
