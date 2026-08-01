variable "name" {
  description = "IAM role name."
  type        = string
}

variable "description" {
  description = "Human-readable description of what the role is for."
  type        = string
  default     = ""
}

variable "assume_role_policy_json" {
  description = "Trust policy (who/what can assume this role)."
  type        = string
}

variable "policy_json" {
  description = "Permissions policy document (JSON string) attached inline to the role."
  type        = string
}

variable "tags" {
  description = "Tags applied to the role."
  type        = map(string)
  default     = {}
}
