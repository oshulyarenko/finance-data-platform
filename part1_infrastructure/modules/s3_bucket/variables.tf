variable "name" {
  description = "Bucket name (globally unique within the LocalStack/AWS account)."
  type        = string
}

variable "versioning_enabled" {
  description = "Whether to enable object versioning."
  type        = bool
  default     = true
}

variable "lifecycle_expiration_days" {
  description = "Days after which objects expire. Null disables the lifecycle rule (e.g. for curated data we want to retain)."
  type        = number
  default     = null
}

variable "tags" {
  description = "Tags applied to the bucket."
  type        = map(string)
  default     = {}
}

variable "logging_enabled" {
  description = <<-EOT
    Whether to attach an access-logging config. Kept as its own plain bool
    (rather than inferring from logging_target_bucket != null) because
    logging_target_bucket is normally a reference to another bucket's id,
    which is unknown at plan time on a first-ever apply -- count can't be
    conditioned on that, only on a value that's statically known up front.
  EOT
  type        = bool
  default     = false
}

variable "logging_target_bucket" {
  description = "Bucket ID to deliver access logs to. Required when logging_enabled = true."
  type        = string
  default     = null
}

variable "logging_target_prefix" {
  description = "Key prefix for delivered access logs. Defaults to '<bucket name>/' if not set."
  type        = string
  default     = null
}
