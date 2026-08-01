# Map-driven config, instantiated via for_each in s3.tf / iam.tf. Mirrors the
# "local.<resource>_map -> single for_each module block" pattern used in
# production (config lives in one place, adding a domain or role means adding
# one map entry, not copy-pasting a resource block).

locals {
  default_tags = {
    Project     = "finance-data-platform"
    Environment = "local"
    ManagedBy   = "terraform"
  }

  # Multi-tenant domains. Each gets its own landing + curated bucket pair.
  # Only "finance" is exercised by part2_pipeline; "marketing" is included to
  # prove the module is genuinely multi-tenant, not finance-hardcoded.
  domains = {
    finance   = {}
    marketing = {}
  }

  # Flatten domains -> one map entry per bucket (landing/curated per domain).
  domain_buckets = merge([
    for domain, _ in local.domains : {
      "${domain}-landing" = {
        domain                    = domain
        layer                     = "landing"
        name                      = "${domain}-data-landing"
        lifecycle_expiration_days = 90 # raw data aged out after 90 days
      }
      "${domain}-curated" = {
        domain                    = domain
        layer                     = "curated"
        name                      = "${domain}-data-curated"
        lifecycle_expiration_days = null # curated output retained indefinitely
      }
    }
  ]...)

  # Roles are defined by (description, policy file). Trust policy is shared --
  # both roles are assumed the same way in this local setup.
  iam_roles = {
    data_engineer = {
      description = "Full read/write access across all domain data lake buckets."
      policy_file = "${path.module}/../../policies/data_engineer_policy.json"
    }
    finance_analyst = {
      description = "Read-only access to the finance domain's curated layer only."
      policy_file = "${path.module}/../../policies/finance_analyst_policy.json"
    }
  }
}
