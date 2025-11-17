#!/bin/bash
set -eux

# Update & install Python + pip
dnf -y update || true
dnf -y install python3-pip curl

# Fetch instance-id via IMDSv2
TOKEN=$(curl -sS -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 21600" || true)
IID=$(curl -sS -H "X-aws-ec2-metadata-token: ${TOKEN}" http://169.254.169.254/latest/meta-data/instance-id || hostname)

# Minimal Flask app
mkdir -p /opt/app
cat >/opt/app/app.py <<'PY'
from flask import Flask, jsonify
import os

app = Flask(__name__)
INSTANCE_ID = os.environ.get("INSTANCE_ID", "unknown")

@app.get("/")
def root():
  return jsonify(message=f"Hello from {INSTANCE_ID}")

@app.get("/health")f
def health():
  return "ok", 200

if __name__ == "__main__":
  app.run(host="0.0.0.0", port=80)
PY

pip3 install --no-input flask

# Systemd unit
cat >/etc/systemd/system/flask-api.service <<UNIT
[Unit]
Description=Simple Flask API
After=network.target

[Service]
Environment=INSTANCE_ID=${IID}
ExecStart=/usr/bin/python3 /opt/app/app.py
Restart=always

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable --now flask-api.service
