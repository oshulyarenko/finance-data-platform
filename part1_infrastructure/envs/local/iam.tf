# Trust policy: who/what may assume these roles. LocalStack's default fake
# account ID is 000000000000; a real deployment would scope this to actual
# IAM users/SSO principals or a CI OIDC provider instead of account root.
data "aws_iam_policy_document" "assume_role_local" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::000000000000:root"]
    }
  }
}

module "iam_role" {
  source   = "../../modules/iam_role"
  for_each = local.iam_roles

  name                    = each.key
  description             = each.value.description
  assume_role_policy_json = data.aws_iam_policy_document.assume_role_local.json
  policy_json             = file(each.value.policy_file)

  tags = local.default_tags
}
