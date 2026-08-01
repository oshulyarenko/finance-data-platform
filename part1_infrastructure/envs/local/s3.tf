# Single, centralized log-delivery target for every data bucket's access
# logs (the conventional AWS pattern -- one log bucket, not one per domain).
# It doesn't log itself (logging_target_bucket left at its null default),
# which would otherwise be a self-referencing loop.
module "access_log_bucket" {
  source = "../../modules/s3_bucket"

  name = "finance-data-platform-access-logs"
  tags = merge(local.default_tags, { Purpose = "access-logs" })
}

resource "aws_s3_bucket_policy" "access_log_bucket" {
  bucket = module.access_log_bucket.bucket_id
  policy = file("${path.module}/../../policies/access_log_bucket_policy.json")
}

module "data_lake_bucket" {
  source   = "../../modules/s3_bucket"
  for_each = local.domain_buckets

  name                      = each.value.name
  versioning_enabled        = true
  lifecycle_expiration_days = each.value.lifecycle_expiration_days
  logging_enabled           = true
  logging_target_bucket     = module.access_log_bucket.bucket_id

  tags = merge(local.default_tags, {
    Domain = each.value.domain
    Layer  = each.value.layer
  })
}
