# Thin, single-resource module: one IAM role + one inline permissions policy.
# Instantiated per role via for_each at the environment root (see envs/local/iam.tf),
# same pattern as modules/s3_bucket -- a map of role configs drives one module block.

resource "aws_iam_role" "this" {
  name                 = var.name
  description          = var.description
  assume_role_policy   = var.assume_role_policy_json
  max_session_duration = 3600
  tags                 = var.tags
}

resource "aws_iam_role_policy" "this" {
  name   = "${var.name}-policy"
  role   = aws_iam_role.this.id
  policy = var.policy_json
}
