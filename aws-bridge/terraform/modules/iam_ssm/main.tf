variable "s3_dr_bucket_arn" {
  type = string
}

variable "kinesis_stream_arn" {
  type = string
}

variable "dynamodb_table_arn" {
  type = string
}

variable "kinesis_stream_name" {
  type = string
}

variable "dynamodb_table_name" {
  type = string
}

variable "mqtt_broker_host" {
  type    = string
  default = "192.168.50.199"
}

# $0 Standard Tier SSM Parameters for Edge Bridge Configuration
resource "aws_ssm_parameter" "kinesis_stream_name" {
  name  = "/smarthome/kinesis/stream_name"
  type  = "String"
  value = var.kinesis_stream_name

  tags = {
    Project   = "Pi-Edge-Homelab"
    ManagedBy = "Terraform"
  }
}

resource "aws_ssm_parameter" "dynamodb_table_name" {
  name  = "/smarthome/dynamodb/table_name"
  type  = "String"
  value = var.dynamodb_table_name

  tags = {
    Project   = "Pi-Edge-Homelab"
    ManagedBy = "Terraform"
  }
}

resource "aws_ssm_parameter" "mqtt_broker_host" {
  name  = "/smarthome/mqtt/broker_host"
  type  = "String"
  value = var.mqtt_broker_host

  tags = {
    Project   = "Pi-Edge-Homelab"
    ManagedBy = "Terraform"
  }
}

# Least-Privilege IAM Policy scoped strictly to S3 DR, Kinesis, DynamoDB, and SSM
resource "aws_iam_policy" "pi_edge_agent_policy" {
  name        = "PiEdgeHomelabAgentPolicy"
  description = "Least-privilege IAM policy allowing Pi backup uploads to S3, IoT telemetry writes to Kinesis/DynamoDB, and SSM config reads"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowOffsiteBackupUploadOnly"
        Effect = "Allow"
        Action = ["s3:PutObject", "s3:ListBucket"]
        Resource = [
          var.s3_dr_bucket_arn,
          "${var.s3_dr_bucket_arn}/*"
        ]
      },
      {
        Sid      = "AllowRadarTelemetryIngestion"
        Effect   = "Allow"
        Action   = ["kinesis:PutRecord", "kinesis:PutRecords", "kinesis:DescribeStream"]
        Resource = [var.kinesis_stream_arn]
      },
      {
        Sid      = "AllowOccupancyStatePersistence"
        Effect   = "Allow"
        Action   = ["dynamodb:PutItem", "dynamodb:Query"]
        Resource = [var.dynamodb_table_arn]
      },
      {
        Sid    = "AllowReadSmarthomeSSMConfig"
        Effect = "Allow"
        Action = ["ssm:GetParameter", "ssm:GetParametersByPath"]
        Resource = [
          aws_ssm_parameter.kinesis_stream_name.arn,
          aws_ssm_parameter.dynamodb_table_name.arn,
          aws_ssm_parameter.mqtt_broker_host.arn
        ]
      }
    ]
  })
}

output "iam_policy_arn" {
  value = aws_iam_policy.pi_edge_agent_policy.arn
}
