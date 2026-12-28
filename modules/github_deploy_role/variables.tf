variable "name" {
  description = "Role name."
  type        = string
}

variable "oidc_provider_arn" {
  description = "IAM OIDC provider for token.actions.githubusercontent.com."
  type        = string
}

variable "repository" {
  description = "GitHub repository, as owner/name."
  type        = string

  validation {
    condition     = can(regex("^[\\w.-]+/[\\w.-]+$", var.repository))
    error_message = "Use the owner/name format, without wildcards."
  }
}

variable "github_environment" {
  description = "GitHub Environment that may assume the role."
  type        = string
}

variable "policy_json" {
  description = "What the role may do."
  type        = string
}
