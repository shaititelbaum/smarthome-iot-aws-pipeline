variable "kinesis_stream_name" {
  description = "Kinesis Data Stream for ESP32-S3 mmWave Radar MQTT Telemetry"
  type        = string
}

variable "dynamodb_table_name" {
  description = "DynamoDB Table for Latest Room Occupancy State"
  type        = string
  default     = "RadarOccupancyEvents"
}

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

resource "aws_dynamodb_table" "radar_occupancy_events" {
  name         = var.dynamodb_table_name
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

output "kinesis_stream_arn" {
  value = aws_kinesis_stream.radar_telemetry_stream.arn
}

output "dynamodb_table_arn" {
  value = aws_dynamodb_table.radar_occupancy_events.arn
}

output "dynamodb_table_name" {
  value = aws_dynamodb_table.radar_occupancy_events.name
}
