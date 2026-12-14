# 📡 Smart Home Dual-Radar IoT Mesh & AWS Hybrid-Cloud Pipeline

![IoT](https://img.shields.io/badge/ESP32--S3-mmWave_Radar_Mesh-teal)
![Terraform](https://img.shields.io/badge/Terraform-AWS_%2F_LocalStack-purple)
![Python](https://img.shields.io/badge/Python-boto3_%2F_MQTT-blue)
![AWS](https://img.shields.io/badge/AWS-Kinesis_%7C_DynamoDB_%7C_S3_Glacier-orange)
[![CI - Security, Terraform & IoT Pipeline Checks](https://github.com/shaititelbaum/smarthome-iot-aws-pipeline/actions/workflows/ci.yml/badge.svg)](https://github.com/shaititelbaum/smarthome-iot-aws-pipeline/actions/workflows/ci.yml)

A hardware-to-cloud IoT telemetry and disaster recovery pipeline connecting **4 custom ESP32-S3 dual-radar sensor nodes** (`ESPHome` + `Mosquitto MQTT` + `Home Assistant`) to an **"AWS-Ready" cloud architecture** (**Terraform + Kinesis Data Streams + DynamoDB + S3 Glacier Lifecycle + Least-Privilege IAM**), developed and validated locally at **$0.00 cost** using **LocalStack**.

> Companion repository to **[`pi-edge-homelab-iac`](https://github.com/shaititelbaum/pi-edge-homelab-iac)** (bare-metal Linux infrastructure, Ansible, hybrid NFSv4 storage tiering, self-healing networking, and Prometheus/Grafana observability).

---

## 🏗 End-to-End Hardware-to-Cloud Architecture

```mermaid
flowchart LR
    subgraph Hardware["1. Edge Hardware (4x ESP32-S3 Nodes)"]
        LD2450["LD2450 Multi-Target Radar\n(UART0 @ 256k baud)"]
        LD2410["LD2410C Breathing/Still Radar\n(UART1 @ 256k baud)"]
        Mic["INMP441 I2S Digital Mic\n(Local Voice Assistant)"]
        ESP["ESP32-S3 (ESP-IDF YAML)"]
        LD2450 --> ESP
        LD2410 --> ESP
        Mic --> ESP
    end

    subgraph Edge_Broker["2. Raspberry Pi Edge Broker"]
        MQTT["Eclipse Mosquitto MQTT\n(192.168.50.199:1883)"]
        HA["Home Assistant Core"]
        ESP -->|Telemetry| MQTT --> HA
    end

    subgraph AWS_Cloud["3. AWS Hybrid-Cloud Bridge (Terraform + LocalStack $0)"]
        Worker["mqtt_to_kinesis.py\n(Python boto3)"]
        Kinesis["Amazon Kinesis Data Stream\n(smarthome-radar-telemetry)"]
        DDB["Amazon DynamoDB\n(RadarOccupancyEvents)"]
        S3["Amazon S3 DR Bucket\nStandard -> IA (7d) -> Glacier (30d) -> Expire (90d)"]
        IAM["Least-Privilege IAM Policy\n(PiEdgeHomelabAgentPolicy)"]
        MQTT -->|Subscribe| Worker -->|PutRecord| Kinesis
        Worker -->|PutItem| DDB
    end
```

---

## 🔧 Engineering Highlights

1. **Declarative Hardware-as-Code (`iot-esphome/node-1.yaml`):**
   * Standard PIR motion sensors fail when occupants are sitting still or sleeping. Each of the 4 **ESP32-S3** nodes runs `ESP-IDF` firmware configured declaratively in YAML with **dual 256,000-baud hardware UART buses** driving both an `LD2450` multi-target tracking radar and an `LD2410C` micro-motion/breathing radar, plus an `INMP441` I2S digital microphone.
2. **Real-Time IoT Streaming (`aws-bridge/mqtt_to_kinesis.py`):**
   * Subscribes to live MQTT occupancy topics on the Raspberry Pi broker (`192.168.50.199:1883`) and streams JSON telemetry into an **Amazon Kinesis Data Stream** (partitioned by `node_id`) while persisting the latest room state in **Amazon DynamoDB**.
3. **Terraform Cloud IaC & S3 Glacier Lifecycle (`aws-bridge/terraform/main.tf`):**
   * Provisions the Kinesis stream, DynamoDB table, least-privilege IAM policy, and an encrypted/versioned **S3 Disaster Recovery bucket** with a lifecycle policy transitioning Pi/NAS snapshots (`Standard` $\rightarrow$ `Standard-IA` at 7d $\rightarrow$ `Glacier` at 30d $\rightarrow$ `Expiration` at 90d).
   * Toggles cleanly between **$0 local AWS emulation (`use_localstack = true`)** and real AWS via a single Terraform variable.

---

## 📂 Repository Structure

```text
smarthome-iot-aws-pipeline/
├── README.md
├── .env.example
├── .gitignore
├── .github/
│   └── workflows/
│       └── ci.yml                     # Gitleaks secret scan, Terraform fmt/validate, Checkov, Compose & Python
├── iot-esphome/
│   ├── node-1.yaml                    # ESP32-S3 dual-UART mmWave radar + I2S mic config
│   └── secrets.yaml.example
├── smarthome-stack/
│   └── docker-compose.yml             # Home Assistant, Mosquitto MQTT, ESPHome
└── aws-bridge/
    ├── docker-compose.localstack.yml  # $0 Local AWS Emulator (S3, Kinesis, DynamoDB, IAM)
    ├── requirements.txt               # boto3, paho-mqtt
    ├── mqtt_to_kinesis.py             # MQTT -> Kinesis & DynamoDB Python bridge
    └── terraform/
        └── main.tf                    # S3 Glacier Lifecycle, Kinesis, DynamoDB, IAM
```

---

## 🚀 Quick Start ($0 LocalStack Verification)

```bash
# 1. Start the $0 LocalStack AWS emulator
cd aws-bridge
docker compose -f docker-compose.localstack.yml up -d

# 2. Provision S3 Glacier Lifecycle, Kinesis Stream, DynamoDB & IAM with Terraform
cd terraform
terraform init
terraform apply -auto-approve

# 3. Stream 4-node ESP32 radar events into Kinesis & DynamoDB
cd ..
pip3 install -r requirements.txt
python3 mqtt_to_kinesis.py --demo
```
