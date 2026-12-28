variable "name" {
  description = "Name of the environment's resources. Also the ALB name, so 32 characters at most."
  type        = string

  validation {
    condition     = length(var.name) <= 32
    error_message = "The ALB name is limited to 32 characters. Shorten the project or environment name."
  }
}

variable "hostname" {
  description = "Public hostname of the API."
  type        = string
}

variable "zone_id" {
  description = "Route 53 zone of the hostname."
  type        = string
}

variable "certificate_arn" {
  description = "ACM certificate, in the same region, that covers the hostname."
  type        = string
}

variable "vpc_id" {
  description = "VPC ID."
  type        = string
}

variable "subnet_ids" {
  description = "Public subnets. The ALB uses all of them, the server uses the first."
  type        = list(string)
}

variable "alb_security_group_id" {
  description = "Security group of the public load balancers."
  type        = string
}

variable "alarm_topic_arn" {
  description = "SNS topic for alarms."
  type        = string
}

variable "ses_identity_arn" {
  description = "SES identity the server may send from."
  type        = string
}

variable "instance_type" {
  description = "x86_64 EC2 instance type."
  type        = string
}

variable "backup_tag" {
  description = "Value of the Backup tag that selects the root volume for snapshots."
  type        = string
}

variable "root_volume_size" {
  description = "Root volume in GiB."
  type        = number
}

variable "key_name" {
  description = "EC2 key pair. Leave null to use Session Manager only."
  type        = string
  default     = null
}

variable "ssh_cidrs" {
  description = "IPv4 ranges allowed to use SSH. Empty means port 22 stays closed."
  type        = list(string)
  default     = []
}

variable "idle_timeout" {
  description = "ALB idle timeout in seconds. nginx is configured from the same value."
  type        = number
}

variable "health_check_path" {
  description = "Path that returns 200 when the application is up."
  type        = string
}

variable "log_retention_days" {
  description = "Retention of the server's log groups."
  type        = number
}

variable "full_monitoring" {
  description = "Create every alarm. When false, only the \"down\" alarm is created."
  type        = bool
}

variable "deletion_protection" {
  description = "Protect the ALB and the server from deletion, and keep the bucket's objects."
  type        = bool
}
