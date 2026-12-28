variable "name" {
  description = "Prefix for resource names."
  type        = string
}

variable "initial_allowed_cidrs" {
  description = "First value of the allowlist. Later changes are made in SSM."
  type        = list(string)

  validation {
    condition     = length(var.initial_allowed_cidrs) > 0
    error_message = "SSM does not accept an empty value. Give at least one address or range."
  }
}
