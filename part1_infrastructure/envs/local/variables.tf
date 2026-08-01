variable "aws_region" {
  description = "AWS region (nominal -- LocalStack does not enforce a real region)."
  type        = string
  default     = "us-east-1"
}

variable "localstack_endpoint" {
  description = "LocalStack edge endpoint."
  type        = string
  default     = "http://localhost:4566"
}
