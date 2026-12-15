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

resource "aws_cloudwatch_log_group" "iot_bridge_logs" {
  name              = "/smarthome/iot-bridge"
  retention_in_days = 14

  tags = {
    Project   = "Pi-Edge-Homelab"
    Component = "ESP32-mmWave-IoT-Pipeline"
  }
}

resource "aws_cloudwatch_metric_alarm" "kinesis_throttling" {
  alarm_name          = "smarthome-kinesis-throttling"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "WriteProvisionedThroughputExceeded"
  namespace           = "AWS/Kinesis"
  period              = 60
  statistic           = "Sum"
  threshold           = 0
  alarm_description   = "Triggers if Kinesis stream throttles incoming ESP32 radar telemetry"

  dimensions = {
    StreamName = aws_kinesis_stream.radar_telemetry_stream.name
  }
}

resource "aws_cloudwatch_metric_alarm" "dynamodb_user_errors" {
  alarm_name          = "smarthome-dynamodb-write-errors"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "UserErrors"
  namespace           = "AWS/DynamoDB"
  period              = 60
  statistic           = "Sum"
  threshold           = 0
  alarm_description   = "Triggers if DynamoDB fails to persist room occupancy events"

  dimensions = {
    TableName = aws_dynamodb_table.radar_occupancy_events.name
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
