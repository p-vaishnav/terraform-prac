variable "region" {
  type        = string
  description = "AWS region"
  default     = "ap-south-1"
}

# Pick an AZ that exists in your region (e.g., us-east-1a)
variable "az" {
  type        = string
  description = "Availability Zone"
  default     = "ap-south-1a"
}

variable "instance_type" {
  type        = string
  description = "EC2 instance type"
  default     = "t2.nano"
}

