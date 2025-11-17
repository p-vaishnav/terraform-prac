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
  region = var.region
}

# --- Networking ---
resource "aws_vpc" "poc" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags = { Name = "poc-vpc" }
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.poc.id
  tags = { Name = "poc-igw" }
}

resource "aws_subnet" "public_1a" {
  vpc_id                  = aws_vpc.poc.id
  cidr_block              = "10.0.1.0/24"
  map_public_ip_on_launch = true
  availability_zone       = var.az
  tags = { Name = "poc-public-1a" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.poc.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }
  tags = { Name = "poc-public-rt" }
}

resource "aws_route_table_association" "public_1a" {
  subnet_id      = aws_subnet.public_1a.id
  route_table_id = aws_route_table.public.id
}

# --- Security group allowing 8080 & SSH ---
resource "aws_security_group" "web_sg" {
  name        = "poc-web-sg"
  description = "Allow HTTP on 8080 and SSH"
  vpc_id      = aws_vpc.poc.id

  ingress {
    description = "HTTP app"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Optional SSH for debugging (remove if not needed)
  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "poc-web-sg" }
}

# --- Latest Amazon Linux 2 AMI (x86_64) ---
data "aws_ami" "amzn2" {
  most_recent = true
  owners      = ["137112412989"] # Amazon

  filter {
    name   = "name"
    values = ["amzn2-ami-hvm-*-x86_64-gp2"]
  }
}

# --- EC2 instance with user_data to run Flask on :8080 ---
resource "aws_instance" "web" {
  ami                         = data.aws_ami.amzn2.id
  instance_type               = var.instance_type
  subnet_id                   = aws_subnet.public_1a.id
  vpc_security_group_ids      = [aws_security_group.web_sg.id]
  associate_public_ip_address = true

  user_data = <<-EOF
              #!/bin/bash
              set -eux
              dnf -y update || yum -y update
              dnf -y install python3 python3-pip || yum -y install python3 python3-pip
              pip3 install --upgrade pip
              pip3 install flask

              cat >/opt/app.py <<'PY'
              from flask import Flask, jsonify
              app = Flask(__name__)
              @app.get("/")
              def hello():
                  return jsonify(message="Hello from Terraform EC2 on port 8080!")
              if __name__ == "__main__":
                  app.run(host="0.0.0.0", port=8080)
              PY

              cat >/etc/systemd/system/poc-web.service <<'UNIT'
              [Unit]
              Description=Simple Flask Web App on 8080
              After=network.target

              [Service]
              ExecStart=/usr/bin/python3 /opt/app.py
              Restart=always
              User=root
              WorkingDirectory=/opt
              Environment=PYTHONUNBUFFERED=1

              [Install]
              WantedBy=multi-user.target
              UNIT

              systemctl daemon-reload
              systemctl enable --now poc-web.service
              EOF

  tags = {
    Name = "poc-web-ec2"
    Role = "web"
  }
}

output "public_ip" {
  value = aws_instance.web.public_ip
}

output "app_url" {
  value = "http://${aws_instance.web.public_ip}:8080/"
}

