output "bucket_names" {
  description = "domain-layer key -> provisioned bucket name"
  value       = { for k, b in module.data_lake_bucket : k => b.bucket_id }
}

output "iam_role_arns" {
  description = "role name -> ARN"
  value       = { for k, r in module.iam_role : k => r.role_arn }
}

output "access_log_bucket" {
  description = "Centralized bucket every data bucket delivers access logs to"
  value       = module.access_log_bucket.bucket_id
}
