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

    subgraph AWS_Cloud["3. AWS Hybrid-Cloud Bridge (Modular Terraform + LocalStack $0)"]
        Worker["mqtt_to_kinesis.py\n(Python boto3 + Optional Slack)"]
        SSM["AWS SSM Parameter Store\n(/smarthome/* @ $0 Standard)"]
        Kinesis["Amazon Kinesis Data Stream\n(smarthome-radar-telemetry)"]
        DDB["Amazon DynamoDB\n(RadarOccupancyEvents)"]
        S3["Amazon S3 DR Bucket\nStandard -> IA (7d) -> Glacier (30d) -> Expire (90d)"]
        IAM["Least-Privilege IAM Policy\n(PiEdgeHomelabAgentPolicy)"]
        SSM -.->|Config| Worker
        MQTT -->|Subscribe| Worker -->|PutRecord| Kinesis
        Worker -->|PutItem| DDB
    end
```

---

## 🔄 S3 Disaster Recovery Lifecycle & CloudWatch Observability

```mermaid
flowchart LR
    Pi["Pi / NAS Nightly Snapshot\n(backup_to_nas.sh)"] -->|S3 PutObject| S3_Std["S3 Standard\n(Days 0–7: Active Restore)"]
    S3_Std -->|Day 7 Transition| S3_IA["S3 Standard-IA\n(Days 7–30: Infrequent Access)"]
    S3_IA -->|Day 30 Transition| S3_Glacier["S3 Glacier Flexible Retrieval\n(Days 30–90: Cold Archive)"]
    S3_Glacier -->|Day 90| S3_Exp["Auto-Expiration\n(Cost Control)"]

    Kinesis["Kinesis Stream\n(1 Shard)"] -->|WriteProvisionedThroughputExceeded > 0| CW_K["CloudWatch Alarm\n(smarthome-kinesis-throttling)"]
    DDB["DynamoDB\n(PAY_PER_REQUEST)"] -->|UserErrors > 0| CW_D["CloudWatch Alarm\n(smarthome-dynamodb-write-errors)"]
    Worker["mqtt_to_kinesis.py"] -->|High-Signal ON Events| Slack["Slack Webhook\n(#smarthome-alerts)"]
```

---

## 🛠️ Real-World Engineering Case Studies (`Problem -> Fix`)

1. **Standard PIR Motion Sensors Fail on Still Occupants $\rightarrow$ Dual-Radar Sensor Fusion (`LD2450` + `LD2410C`):**
   * **Problem:** Standard infrared (PIR) sensors only detect large heat movement—so lights turn off while sitting at a desk or sleeping, and single-radar setups struggle to balance wide X/Y tracking with micro-motion breathing detection.
   * **Fix:** Dedicated **dual 256,000-baud hardware UART buses** on each ESP32-S3 pairing an `LD2450` (multi-target X/Y zone tracking) with an `LD2410C` (sub-millimeter static/breathing presence), with per-gate sensitivity & timeout tuning exposed in ESPHome.
2. **Fleet Configuration Drift Across 4 Rooms $\rightarrow$ DRY `packages:` + `substitutions:` Hardware-as-Code:**
   * **Problem:** Copying 95+ lines of `ESP-IDF` YAML across `node-1`..`node-4` causes pinout/firmware drift whenever a sensor parameter changes.
   * **Fix:** Extracted one shared blueprint ([`iot-esphome/common/dual-radar-base.yaml`](iot-esphome/common/dual-radar-base.yaml)) included via ESPHome `packages:` + `substitutions:`, so each room node only declares `node_name` and `friendly_name`.
3. **Cloud Outages & Silent Pipeline Failures $\rightarrow$ Local MQTT Edge + Kinesis Ordering + CloudWatch Alarms:**
   * **Problem:** Sending microcontroller telemetry straight to AWS over HTTP fails during WAN drops, and a single Kinesis shard (`1,000 rec/s`) can silently throttle if a sensor loops.
   * **Fix:** **Mosquitto MQTT** keeps local Home Assistant automations running offline at `<5 ms`; `mqtt_to_kinesis.py` streams ordered per-node events (`PartitionKey = node_id`) to Kinesis + DynamoDB, while **CloudWatch Metric Alarms** immediately flag Kinesis throttling and DynamoDB write errors.
4. **Surprise AWS Cloud Bills During Dev & Long-Term Backups $\rightarrow$ `$0` LocalStack + SSM + S3 Glacier Tiering:**
   * **Problem:** Running Kinesis 24/7 during development costs `~$11/month`, and keeping nightly Pi/NAS snapshots in S3 Standard indefinitely wastes storage budget.
   * **Fix:** Full local parity at **`$0.00`** via **LocalStack 4.0** + **SSM Parameter Store (Standard)** toggled by `use_localstack = true`, paired with automated S3 lifecycle transitions (`Standard` $\rightarrow$ `Standard-IA` at 7d $\rightarrow$ `Glacier` at 30d $\rightarrow$ `Expire` at 90d).
5. **Analog Mic Noise on Microcontrollers $\rightarrow$ 24-Bit Digital `INMP441` I2S Audio Bus:**
   * **Problem:** Cheap analog electret mics on ESP32 ADC pins suffer from Wi-Fi RF interference and power-rail hum, breaking wake-word accuracy.
   * **Fix:** Wired an **INMP441 MEMS microphone** over a dedicated **I2S digital bus** (`WS=GPIO2`, `SCK=GPIO42`, `SD=GPIO1`) directly into ESPHome’s local `voice_assistant` pipeline—enabling private voice commands and Slack wake alerts without cloud audio-recording fees.

---

## 🌍 Real-World Use Cases & Deployment Topologies

* **Non-Intrusive Elderly & Health Monitoring (Privacy-First):** Tracks breathing/sleeping presence (`Still Sleeping Presence`) and prolonged room inactivity using 24GHz mmWave radar—**no cameras required**—with real-time Slack alerts for anomalous events.
* **Home Security & Acoustic + Radar Correlation:** Combines `LD2450` multi-target X/Y zone tracking with `INMP441` I2S voice/wake triggers to fire instant `#smarthome-alerts` Slack notifications when armed/away. *(Planned acoustic extension on the same 24-bit I2S hardware: pairing sudden high-dB / loud-noise thresholds—such as forced entry, glass break, or shouting/distress—with simultaneous `LD2450`/`LD2410C` radar occupancy to eliminate false alarms and detect real security or safety incidents.)*
* **True Occupancy Energy Automation:** Distinguishes *empty room* vs. *person sitting still at a desk*, eliminating false shutoffs for HVAC and lighting.
* **Flexible Mounting & Sensitivity Tuning:** Supports wall/corner mounting (using `LD2450` X/Y coordinates for zone exclusion like fans/curtains) or ceiling/bedside mounting (using `LD2410C` static gate thresholds tuned via ESPHome).

### Floor Plan Coverage & Sensor Placement

| Living Room & Entryway (Security & Zone Exclusion) | Bedroom & Elderly Health Monitoring (Camera-Free) |
| :---: | :---: |
| ![Living Room Floor Plan](docs/images/floorplan-living-room-security.png) | ![Bedroom Elderly Care Floor Plan](docs/images/floorplan-bedroom-elderly-care.png) |

---

## 📐 Hardware Specifications, Coverage & Known Limitations

| Component | Key Specifications & Range | Real-World Role | Known Limitations & Engineering Constraints |
| :--- | :--- | :--- | :--- |
| **HLK-LD2450** | 24GHz FMCW, up to **6m** range, **±60° azimuth / ±35° elevation**, tracks **3 targets** (X/Y + velocity) | Multi-target room tracking & exclusion zones | Weaker at detecting completely motionless/sleeping targets; requires line-of-sight (blocked by metal/thick concrete) |
| **HLK-LD2410C** | 24GHz FMCW, **~5–6m** range, **±60°** cone, **0.75m range gates** (`Gate 0–8`) | Static sitting, micro-motion & breathing (`Still Sleeping Presence`) | Single-zone only (no X/Y multi-target coordinates); requires per-gate sensitivity tuning near ceiling fans/pets |
| **INMP441 I2S Mic** | Omnidirectional **~3–5m** pickup, **24-bit I2S** digital audio (`61 dBA` SNR) | Local Home Assistant voice pipeline & Slack wake alerts (no analog ADC hum) | Sensitive to 3.3V power rail noise & long jumper wires (`WS/SCK/SD` clock jitter) |
| **ESP32-S3-N16R8** | Dual-core MCU, dual **256k-baud** hardware UARTs + I2S + Wi-Fi 4 | Edge sensor fusion & OTA firmware (`ESP-IDF`) | **2.4GHz Wi-Fi only** (no 5GHz); shares RF spectrum, mitigated via dedicated IoT SSID |
| **Kinesis Stream** | `PROVISIONED` (`1` shard): **1 MB/s** or **1,000 records/sec** ingress | Ordered (`node_id`), replayable cloud telemetry | Provisioned shard costs `~$0.015/hr` on real AWS; protected by CloudWatch throttling alarm |

### Hardware Build: From Raw Wires to 3D-Printed Nodes

<p align="center">
  <img src="docs/images/hardware-workbench-build.jpg" alt="Hands-On Hardware Workbench: ESP32-S3, Dual mmWave Radars, INMP441 Mic and Wiring Tools" width="880" /><br />
  <em>Hands-on bench build: wiring the ESP32-S3-N16R8 to the LD2450, LD2410C, external antenna, and INMP441 I2S microphone</em>
</p>

| 1. ESP32-S3-N16R8 MCU | 2. Dual-Radar + I2S Wiring | 3. Custom 3D-Printed Enclosure |
| :---: | :---: | :---: |
| <img src="docs/images/hardware-esp32-s3-board.jpg" alt="ESP32-S3-N16R8 DevKit" width="280" /> | <img src="docs/images/hardware-dual-radar-wiring.jpg" alt="Dual-Radar Prototype Wiring" width="280" /> | <img src="docs/images/hardware-3d-enclosure-node.jpg" alt="3D-Printed ESP32-S3 Sensor Node" width="280" /> |

### Live mmWave Calibration & Per-Gate Sensitivity Tuning

| LD2450 Multi-Target 2D Radar Cone | LD2410C Live Engineering Mode (1.53m Lock) |
| :---: | :---: |
| <img src="docs/images/radar-ld2450-tracking.png" alt="LD2450 Live 2D Target Tracking" width="320" /> | <img src="docs/images/radar-ld2410-engineering-mode.png" alt="LD2410C Stationary Lock and Gate Sensitivity" width="320" /> |

| Adjustable Range & Timeout Parameters (`0.75m` / `5s` / `6m`) | Per-Gate Motion & Static Energy Thresholds (`Gate 0–8`) | Desktop Serial Calibration Utility (`256k` Baud) |
| :---: | :---: | :---: |
| <img src="docs/images/radar-ld2410-parameters.png" alt="LD2410C Adjustable Radar Parameters" width="250" /> | <img src="docs/images/radar-ld2410-energy-thresholds.png" alt="LD2410C Per-Gate Energy Threshold Curves" width="260" /> | <img src="docs/images/radar-ld2410-desktop-tool.jpg" alt="LD2410 Desktop Serial Engineering Mode Tool" width="340" /> |

### ESPHome Device Builder & Home Assistant Fleet Interface

<p align="center">
  <img src="docs/images/esphome-device-fleet.png" alt="ESPHome Device Builder 4-Node Fleet Overview" width="880" /><br />
  <em>ESPHome Device Builder fleet view (4 configured ESP32-S3 room nodes; 2 powered during bench testing)</em>
</p>

| ESPHome Dual-UART (`ESP-IDF`) YAML Config | Live ESPHome OTA Radar & Acoustic Logs |
| :---: | :---: |
| <img src="docs/images/esphome-yaml-editor.png" alt="ESPHome Device Builder Dual-UART YAML Editor" width="380" /> | <img src="docs/images/esphome-live-radar-logs.png" alt="ESPHome Live OTA Radar and Acoustic Logs" width="360" /> |

| Home Assistant ESPHome Integration (`4 Nodes · 128 Entities`) | Home Assistant `Node 1` Live Presence & Telemetry |
| :---: | :---: |
| <img src="docs/images/homeassistant-esphome-fleet.png" alt="Home Assistant ESPHome 4-Node 128-Entity Integration" width="420" /> | <img src="docs/images/homeassistant-node1-telemetry.png" alt="Home Assistant Node 1 Live Sensor Dashboard" width="460" /> |

---

## 🔧 Engineering Highlights

1. **DRY Declarative Hardware-as-Code (`iot-esphome/`):**
   * Standard PIR motion sensors fail when occupants are sitting still or sleeping. Using ESPHome's **`packages:` + `substitutions:`** pattern, one shared blueprint (`common/dual-radar-base.yaml`) defines the **ESP32-S3** `ESP-IDF` firmware—**dual 256,000-baud hardware UART buses** driving an `LD2450` multi-target tracking radar and an `LD2410C` micro-motion/breathing radar, plus an `INMP441` I2S digital microphone—so scaling across all 4 room nodes (`node-1`..`node-4`) requires zero duplicated YAML.
2. **Real-Time IoT Streaming & Opt-In Alerting (`aws-bridge/mqtt_to_kinesis.py`):**
   * Loads runtime configuration from **$0 AWS SSM Parameter Store** (`/smarthome/*`, with `.env` fallback), subscribes to live MQTT occupancy topics on the Raspberry Pi broker (`192.168.50.199:1883`), streams JSON telemetry into an **Amazon Kinesis Data Stream** (partitioned by `node_id`), persists room state in **Amazon DynamoDB**, and optionally sends **Slack webhook** alerts for high-signal occupancy/voice events.
3. **Modular Terraform Cloud IaC & S3 Glacier Lifecycle (`aws-bridge/terraform/`):**
   * Organized into reusable modules (`modules/s3_dr`, `modules/telemetry_pipeline`, `modules/iam_ssm`) provisioning the Kinesis stream, DynamoDB table, SSM Parameter Store config, least-privilege IAM policy, and an encrypted/versioned **S3 Disaster Recovery bucket** with a lifecycle policy (`Standard` $\rightarrow$ `Standard-IA` at 7d $\rightarrow$ `Glacier` at 30d $\rightarrow$ `Expiration` at 90d).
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
│   ├── common/
│   │   └── dual-radar-base.yaml       # DRY ESP32-S3 dual-UART mmWave + I2S mic blueprint
│   ├── node-1.yaml                    # Parameterized fleet node (`substitutions:` + `packages:`)
│   └── secrets.yaml.example
├── smarthome-stack/
│   └── docker-compose.yml             # Home Assistant, Mosquitto MQTT, ESPHome
└── aws-bridge/
    ├── docker-compose.localstack.yml  # $0 Local AWS Emulator (S3, Kinesis, DynamoDB, IAM, SSM, CloudWatch)
    ├── requirements.txt               # boto3, paho-mqtt
    ├── mqtt_to_kinesis.py             # MQTT -> Kinesis, DynamoDB & Slack bridge (SSM-configured)
    └── terraform/
        ├── main.tf                    # Root module wiring s3_dr, telemetry_pipeline & iam_ssm
        ├── variables.tf
        ├── outputs.tf
        └── modules/
            ├── s3_dr/main.tf          # Encrypted S3 DR bucket + 7d/30d/90d Glacier lifecycle
            ├── telemetry_pipeline/main.tf # Kinesis, DynamoDB PAY_PER_REQUEST & CloudWatch Alarms/Logs
            └── iam_ssm/main.tf        # Least-privilege IAM policy + $0 SSM Parameter Store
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

# 3. Stream 4-node ESP32 radar events into Kinesis, DynamoDB & optional Slack
cd ..
cp ../.env.example ../.env   # Optional: add SLACK_WEBHOOK_URL for live Slack alerts
pip3 install -r requirements.txt
python3 mqtt_to_kinesis.py --demo
```

### Verified Cloud Telemetry & Real-Time Slack Alerting

| LocalStack CLI Verification (SSM + Kinesis + DynamoDB + CloudWatch) | Color-Coded `#smarthome-alerts` Slack Cards |
| :---: | :---: |
| <img src="docs/images/aws-localstack-terminal.png" alt="LocalStack SSM, Kinesis, DynamoDB Scan, and CloudWatch Alarms" width="480" /> | <img src="docs/images/slack-smarthome-alerts.png" alt="Color-Coded SmartHome IoT Slack Alerts" width="380" /> |

---

## ☁️ Deploying to Real AWS (1-Variable Switch)

Every Terraform resource and `boto3` call in this repo targets standard AWS APIs—only the endpoint switches between LocalStack (`http://localhost:4566`) and real AWS:

```bash
# 1. Authenticate with AWS CLI (IAM user / SSO, never root)
aws configure

# 2. Provision on real AWS (use a globally unique S3 bucket name)
cd aws-bridge/terraform
terraform apply -var="use_localstack=false" -var="dr_bucket_name=shai-homelab-dr-backups-prod"

# 3. Clear AWS_ENDPOINT_URL in .env and run the bridge
cd ..
AWS_ENDPOINT_URL="" python3 mqtt_to_kinesis.py --demo
```

> **Cost Note:** S3, DynamoDB (`PAY_PER_REQUEST`), SSM Standard, IAM, and the first 10 CloudWatch alarms fall under `$0`/Free Tier low-usage pricing, while a provisioned Kinesis shard costs `~$0.015/hr` (`~$11/month`) if left running 24/7—run `terraform destroy -var="use_localstack=false" -var="dr_bucket_name=..."` after testing.

---

## 🧠 Architectural Decisions & Trade-offs

* **Region Selection (`il-central-1` vs. `us-east-1`):** Configured `il-central-1` (Tel Aviv) for low-latency Israeli smart-home telemetry (~5–15 ms vs. ~150+ ms to `us-east-1`). For non-latency-sensitive production workloads, `us-east-1` or `eu-west-1` would be preferred for lower per-unit pricing and earliest AWS service availability.
* **MQTT at the Edge vs. Kinesis in the Cloud (vs. SNS/SQS):** Microcontrollers cannot run heavy `boto3` SigV4 requests reliably or survive WAN outages. **Mosquitto MQTT** (the local equivalent of **AWS IoT Core**) handles ultra-lightweight local pub/sub on the Pi, while **Kinesis Data Streams** handles ordered (`PartitionKey = node_id`), replayable cloud ingestion—unlike **SQS** (point-to-point job queue, deleted after read) or **SNS** (fire-and-forget push fan-out).
* **$0 SSM Parameter Store vs. Secrets Manager:** Runtime parameters (`/smarthome/*`) use **AWS SSM Parameter Store (Standard)**, which is **$0.00/month** in real AWS and supported natively in LocalStack—avoiding Secrets Manager's per-secret monthly fee for non-rotating config.
* **Serverless Regional Services vs. VPC/Subnets:** S3, Kinesis, DynamoDB, SSM, and IAM are regional/serverless AWS services that do not live inside a VPC, so provisioning empty VPC subnets is intentionally omitted. Remote edge access to the Pi stays off the public internet via the **WireGuard/Tailscale** zero-trust mesh managed in [`pi-edge-homelab-iac`](https://github.com/shaititelbaum/pi-edge-homelab-iac).
