# Thin, single-resource module: one S3 bucket, wired up with encryption,
# versioning, a public-access block, and an optional expiry lifecycle rule.
# Instantiated per domain/layer via for_each at the environment root
# (see envs/local/s3.tf) rather than duplicated per bucket.

# This bucket resource is also flagged by tfsec (aws-s3-enable-bucket-logging)
# whenever logging_enabled = false -- true for every bucket EXCEPT the
# access-log target bucket itself (envs/local/s3.tf's module.access_log_bucket
# deliberately leaves it at the default false, since a log bucket logging
# itself is a self-referencing loop AWS itself advises against). Suppressed
# below rather than left failing, but note this comment applies to every
# instance of this resource block across every module call -- if a future
# bucket is added here and its logging_enabled is left unset by mistake, this
# ignore will silently mask that regression too. Worth revisiting if more
# buckets get added to this module.
#tfsec:ignore:aws-s3-enable-bucket-logging
resource "aws_s3_bucket" "this" {
  bucket = var.name
  tags   = var.tags
}

# The brief explicitly asks for SSE-S3 (AES256), not SSE-KMS with a
# customer-managed key. Accepted finding, not fixed, because "fixing" it
# means not doing what was asked. See README Trade-offs.
#tfsec:ignore:aws-s3-encryption-customer-key
resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256" # SSE-S3
    }
  }
}

resource "aws_s3_bucket_versioning" "this" {
  bucket = aws_s3_bucket.this.id

  versioning_configuration {
    status = var.versioning_enabled ? "Enabled" : "Suspended"
  }
}

resource "aws_s3_bucket_public_access_block" "this" {
  bucket = aws_s3_bucket.this.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_logging" "this" {
  count = var.logging_enabled ? 1 : 0

  bucket        = aws_s3_bucket.this.id
  target_bucket = var.logging_target_bucket
  target_prefix = coalesce(var.logging_target_prefix, "${var.name}/")
}

resource "aws_s3_bucket_lifecycle_configuration" "this" {
  count  = var.lifecycle_expiration_days == null ? 0 : 1
  bucket = aws_s3_bucket.this.id

  rule {
    id     = "expire-objects"
    status = "Enabled"

    filter {}

    expiration {
      days = var.lifecycle_expiration_days
    }

    noncurrent_version_expiration {
      noncurrent_days = var.lifecycle_expiration_days
    }
  }
}
