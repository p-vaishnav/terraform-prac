variable "region" {
  type        = string
  description = "AWS region"
  default     = "ap-south-1"
}

variable "project_name" {
  type        = string
  description = "Name prefix for resources"
  default     = "alb-ec2-poc"
}

variable "instance_type" {
  type        = string
  description = "EC2 instance type for the ASG"
  default     = "t3.micro"
}

variable "desired_capacity" {
  type        = number
  description = "Number of EC2 instances behind the ALB"
  default     = 3
}
