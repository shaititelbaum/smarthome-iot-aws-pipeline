# ==============================================================================
# Step 3: "AWS-Ready" Hybrid Cloud Bridge (Terraform + LocalStack / AWS)
# Connects the physical Raspberry Pi + 3.7TB NAS & ESP32 Radar Fleet to AWS:
#   1. S3 Offsite DR Backup Bucket with Lifecycle Tiering:
#      Standard -> Standard-IA (7d) -> Glacier Flexible Retrieval (30d) -> Expire (90d)
#   2. AWS Kinesis Data Stream ("smarthome-radar-telemetry") ingesting real-time
#      mmWave radar presence events from the Pi's Mosquitto MQTT broker.
#   3. Amazon DynamoDB Table ("RadarOccupancyEvents") for serverless telemetry state.
#   4. Least-Privilege IAM Policy scoped strictly to the Pi Edge Agent.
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

variable "use_localstack" {
  description = "Set to true for $0 local AWS emulation via LocalStack; false for real AWS cloud."
  type        = bool
  default     = true
}

variable "aws_region" {
  description = "Target AWS Region"
  type        = string
  default     = "il-central-1"
}

variable "dr_bucket_name" {
  description = "S3 Bucket for Raspberry Pi Offsite Disaster Recovery Snapshots"
  type        = string
  default     = "shai-homelab-dr-backups"
}

variable "kinesis_stream_name" {
  description = "Kinesis Data Stream for ESP32-S3 mmWave Radar MQTT Telemetry"
  type        = string
  default     = "smarthome-radar-telemetry"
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
      s3       = "http://localhost:4566"
      kinesis  = "http://localhost:4566"
      dynamodb = "http://localhost:4566"
      iam      = "http://localhost:4566"
      sts      = "http://localhost:4566"
    }
  }
}

# ------------------------------------------------------------------------------
# 1. S3 Offsite Disaster Recovery Bucket + AWS SAA Lifecycle Tiering Policy
# ------------------------------------------------------------------------------
resource "aws_s3_bucket" "homelab_dr_backups" {
  bucket = var.dr_bucket_name

  tags = {
    Project     = "Pi-Edge-Homelab"
    Environment = "Production-DR"
    ManagedBy   = "Terraform"
  }
}

resource "aws_s3_bucket_versioning" "homelab_dr_versioning" {
  bucket = aws_s3_bucket.homelab_dr_backups.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "homelab_dr_encryption" {
  bucket = aws_s3_bucket.homelab_dr_backups.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "homelab_dr_private" {
  bucket                  = aws_s3_bucket.homelab_dr_backups.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "homelab_dr_lifecycle" {
  bucket = aws_s3_bucket.homelab_dr_backups.id

  rule {
    id     = "pi-backup-glacier-tiering"
    status = "Enabled"

    filter {
      prefix = ""
    }

    # After 7 days (when local NAS prunes its copy), move S3 copy to Standard-IA
    transition {
      days          = 7
      storage_class = "STANDARD_IA"
    }

    # After 30 days, archive to low-cost S3 Glacier Flexible Retrieval
    transition {
      days          = 30
      storage_class = "GLACIER"
    }

    # Expire old snapshots after 90 days
    expiration {
      days = 90
    }
  }
}

# ------------------------------------------------------------------------------
# 2. AWS Kinesis Data Stream for ESP32-S3 mmWave Radar IoT Telemetry
# ------------------------------------------------------------------------------
resource "aws_kinesis_stream" "radar_telemetry_stream" {
  name             = var.kinesis_stream_name
  shard_count      = 1
  retention_period = 24

  stream_mode_details {
    stream_mode = "PROVISIONED"
  }

  tags = {
    Project   = "Pi-Edge-Homelab"
    Component = "ESP32-mmWave-IoT-Pipeline"
  }
}

# ------------------------------------------------------------------------------
# 3. Amazon DynamoDB Table for Latest Room Occupancy State
# ------------------------------------------------------------------------------
resource "aws_dynamodb_table" "radar_occupancy_events" {
  name         = "RadarOccupancyEvents"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "node_id"
  range_key    = "timestamp"

  attribute {
    name = "node_id"
    type = "S"
  }

  attribute {
    name = "timestamp"
    type = "S"
  }

  tags = {
    Project   = "Pi-Edge-Homelab"
    Component = "ESP32-mmWave-IoT-Pipeline"
  }
}

# ------------------------------------------------------------------------------
# 4. Least-Privilege IAM Policy for the Raspberry Pi Edge Agent
# ------------------------------------------------------------------------------
resource "aws_iam_policy" "pi_edge_agent_policy" {
  name        = "PiEdgeHomelabAgentPolicy"
  description = "Least-privilege IAM policy allowing Pi backup uploads to S3 and IoT telemetry writes to Kinesis/DynamoDB"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "AllowOffsiteBackupUploadOnly"
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:ListBucket"]
        Resource = [
          aws_s3_bucket.homelab_dr_backups.arn,
          "${aws_s3_bucket.homelab_dr_backups.arn}/*"
        ]
      },
      {
        Sid      = "AllowRadarTelemetryIngestion"
        Effect   = "Allow"
        Action   = ["kinesis:PutRecord", "kinesis:PutRecords", "kinesis:DescribeStream"]
        Resource = [aws_kinesis_stream.radar_telemetry_stream.arn]
      },
      {
        Sid      = "AllowOccupancyStatePersistence"
        Effect   = "Allow"
        Action   = ["dynamodb:PutItem", "dynamodb:Query"]
        Resource = [aws_dynamodb_table.radar_occupancy_events.arn]
      }
    ]
  })
}

output "s3_dr_bucket_arn" {
  value = aws_s3_bucket.homelab_dr_backups.arn
}

output "kinesis_stream_arn" {
  value = aws_kinesis_stream.radar_telemetry_stream.arn
}

output "dynamodb_table_name" {
  value = aws_dynamodb_table.radar_occupancy_events.name
}
