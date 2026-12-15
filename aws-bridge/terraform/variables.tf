variable "use_localstack" {
  description = "Set to true for $0 local AWS emulation via LocalStack; false for real AWS cloud."
  type        = bool
  default     = true
}

variable "aws_region" {
  description = "Target AWS Region (il-central-1 for low-latency Israeli smart-home telemetry; us-east-1 for lowest general cost)."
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

variable "dynamodb_table_name" {
  description = "DynamoDB Table for Latest Room Occupancy State"
  type        = string
  default     = "RadarOccupancyEvents"
}
