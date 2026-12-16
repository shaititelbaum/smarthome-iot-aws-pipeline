#!/usr/bin/env python3
"""
Edge-to-Cloud IoT Telemetry Bridge (Mosquitto MQTT -> AWS Kinesis, DynamoDB & Slack)
Connects the Raspberry Pi's 4 ESP32-S3 dual-radar nodes (LD2450 + LD2410C)
to an AWS Kinesis Data Stream and DynamoDB table (via LocalStack or real AWS),
reading runtime config from AWS SSM Parameter Store (with .env fallback)
and sending optional Slack alerts when SLACK_WEBHOOK_URL is configured.

Usage:
  # Run a quick verification test sending radar events from all 4 ESP32 nodes:
  python3 mqtt_to_kinesis.py --demo

  # Or subscribe live to the Pi's Mosquitto MQTT broker (192.168.50.199:1883):
  python3 mqtt_to_kinesis.py --live
"""
import argparse
import datetime
import json
import os
import time
import urllib.request
import boto3
from botocore.exceptions import BotoCoreError, ClientError

AWS_ENDPOINT_URL = os.environ.get("AWS_ENDPOINT_URL", "http://localhost:4566")
AWS_REGION = os.environ.get("AWS_DEFAULT_REGION", "il-central-1")
KINESIS_STREAM = os.environ.get("KINESIS_STREAM_NAME", "smarthome-radar-telemetry")
DYNAMODB_TABLE = os.environ.get("DYNAMODB_TABLE_NAME", "RadarOccupancyEvents")
MQTT_BROKER = os.environ.get("MQTT_BROKER_HOST", "192.168.50.199")
MQTT_PORT = int(os.environ.get("MQTT_BROKER_PORT", "1883"))
SLACK_WEBHOOK_URL = os.environ.get("SLACK_WEBHOOK_URL", "").strip()

ALERT_TRIGGERS = ("tracking_target", "voice_assistant", "alert", "noise", "sound", "db")


def get_aws_clients():
    kwargs = {
        "region_name": AWS_REGION,
        "aws_access_key_id": os.environ.get("AWS_ACCESS_KEY_ID", "test"),
        "aws_secret_access_key": os.environ.get("AWS_SECRET_ACCESS_KEY", "test"),
    }
    if AWS_ENDPOINT_URL:
        kwargs["endpoint_url"] = AWS_ENDPOINT_URL

    ssm = boto3.client("ssm", **kwargs)
    load_ssm_config(ssm)

    kinesis = boto3.client("kinesis", **kwargs)
    dynamodb = boto3.resource("dynamodb", **kwargs)
    return kinesis, dynamodb.Table(DYNAMODB_TABLE)


def load_ssm_config(ssm_client) -> None:
    """Load runtime config from $0 AWS SSM Parameter Store with .env fallback."""
    global KINESIS_STREAM, DYNAMODB_TABLE, MQTT_BROKER
    try:
        resp = ssm_client.get_parameters_by_path(Path="/smarthome", Recursive=True)
        params = {p["Name"]: p["Value"] for p in resp.get("Parameters", [])}
        if "/smarthome/kinesis/stream_name" in params:
            KINESIS_STREAM = params["/smarthome/kinesis/stream_name"]
        if "/smarthome/dynamodb/table_name" in params:
            DYNAMODB_TABLE = params["/smarthome/dynamodb/table_name"]
        if "/smarthome/mqtt/broker_host" in params:
            MQTT_BROKER = params["/smarthome/mqtt/broker_host"]
        if params:
            print(f"[SSM] Loaded {len(params)} parameters from /smarthome/*")
    except (BotoCoreError, ClientError):
        pass


def send_slack_alert(node_id: str, sensor_type: str, state: str, shard_id: str, now_iso: str) -> None:
    """Send an opt-in Slack webhook notification for high-signal occupancy/voice events."""
    if not SLACK_WEBHOOK_URL or state != "ON":
        return
    if not any(trigger in sensor_type for trigger in ALERT_TRIGGERS):
        return

    if "alert" in sensor_type or "noise" in sensor_type or "sound" in sensor_type:
        color = "#E01E5A"
        severity = "CRITICAL"
    elif "voice_assistant" in sensor_type:
        color = "#36C5F0"
        severity = "VOICE"
    else:
        color = "#2EB67D"
        severity = "ACTIVE"

    body = json.dumps({
        "attachments": [
            {
                "color": color,
                "mrkdwn_in": ["text", "fields"],
                "fallback": f"SmartHome IoT Alert | {node_id} | {sensor_type} = {state}",
                "text": f":satellite_antenna: *SmartHome IoT Alert [{severity}]*  |  `{node_id}` (`ESP32-S3 Dual-Radar`)",
                "fields": [
                    {"title": "Sensor Event", "value": f"`{sensor_type}` = *{state}*", "short": True},
                    {"title": "Cloud Pipeline", "value": f"`{KINESIS_STREAM}` -> `{DYNAMODB_TABLE}`", "short": True},
                ],
                "footer": f"AWS Region: {AWS_REGION}  |  Kinesis: {shard_id}  |  {now_iso[:19]}Z",
            }
        ]
    }).encode("utf-8")
    req = urllib.request.Request(
        SLACK_WEBHOOK_URL,
        data=body,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=5):
            print(f"[SLACK] Alert delivered for {node_id}/{sensor_type}")
    except Exception as exc:
        print(f"[SLACK WARN] Failed to deliver alert: {exc}")


def publish_telemetry_event(kinesis_client, ddb_table, node_id: str, sensor_type: str, state: str) -> None:
    now_iso = datetime.datetime.now(datetime.timezone.utc).isoformat()
    payload = {
        "node_id": node_id,
        "timestamp": now_iso,
        "sensor_type": sensor_type,
        "occupancy_state": state,
        "hardware": "ESP32-S3-Dual-UART-mmWave",
    }

    # 1. Stream event into AWS Kinesis Data Stream (partitioned by node_id)
    response = kinesis_client.put_record(
        StreamName=KINESIS_STREAM,
        Data=json.dumps(payload).encode("utf-8"),
        PartitionKey=node_id,
    )
    shard_id = response.get("ShardId", "shardId-000000000000")

    # 2. Persist state in DynamoDB
    ddb_table.put_item(Item=payload)
    print(f"[KINESIS -> {shard_id}] {node_id} | {sensor_type} = {state} (persisted to DynamoDB)")

    # 3. Optional Slack notification
    send_slack_alert(node_id, sensor_type, state, shard_id, now_iso)


def run_demo_mode() -> None:
    kinesis_client, ddb_table = get_aws_clients()
    sample_events = [
        ("node-1", "ld2450_room_tracking_target", "ON"),
        ("node-1", "ld2410_still_occupancy_presence", "ON"),
        ("node-2", "ld2410_still_sleeping_presence", "ON"),
        ("node-2", "ld2410_elderly_inactivity_alert", "ON"),
        ("node-3", "ld2450_zone_intrusion_alert", "ON"),
        ("node-3", "ld2450_room_tracking_target", "OFF"),
        ("node-4", "inmp441_voice_assistant_wake", "ON"),
    ]
    print(f"[INFO] Streaming 4-Node ESP32-S3 Radar Telemetry to {KINESIS_STREAM} ({AWS_ENDPOINT_URL})...")
    for node_id, sensor_type, state in sample_events:
        publish_telemetry_event(kinesis_client, ddb_table, node_id, sensor_type, state)
        time.sleep(0.2)
    print("[OK] All ESP32 radar telemetry events ingested into Kinesis & DynamoDB.")


def run_live_mqtt_bridge() -> None:
    import paho.mqtt.client as mqtt

    kinesis_client, ddb_table = get_aws_clients()

    def on_connect(client, userdata, flags, rc, properties=None):
        print(f"[MQTT] Connected to Pi Mosquitto Broker at {MQTT_BROKER}:{MQTT_PORT}")
        client.subscribe("esphome/#")
        client.subscribe("homeassistant/binary_sensor/#")

    def on_message(client, userdata, msg):
        topic_parts = msg.topic.split("/")
        node_id = topic_parts[1] if len(topic_parts) > 1 else "node-1"
        sensor_type = "_".join(topic_parts[2:]) if len(topic_parts) > 2 else msg.topic
        state = msg.payload.decode("utf-8", errors="ignore")
        publish_telemetry_event(kinesis_client, ddb_table, node_id, sensor_type, state)

    client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
    client.on_connect = on_connect
    client.on_message = on_message
    client.connect(MQTT_BROKER, MQTT_PORT, 60)
    client.loop_forever()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="ESP32 MQTT to AWS Kinesis Telemetry Bridge")
    parser.add_argument("--demo", action="store_true", help="Send sample radar telemetry events to Kinesis/DynamoDB")
    parser.add_argument("--live", action="store_true", help="Subscribe live to Pi Mosquitto MQTT broker")
    args = parser.parse_args()

    if args.live:
        run_live_mqtt_bridge()
    else:
        run_demo_mode()
