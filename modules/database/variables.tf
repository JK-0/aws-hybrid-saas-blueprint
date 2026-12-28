variable "name" {
  description = "Instance identifier and name prefix."
  type        = string
}

variable "vpc_id" {
  description = "VPC of the security group."
  type        = string
}

variable "subnet_ids" {
  description = "Isolated subnets, in at least two availability zones."
  type        = list(string)
}

variable "client_security_group_ids" {
  description = "Security groups allowed to connect, keyed by a static name."
  type        = map(string)
}

variable "alarm_topic_arn" {
  description = "SNS topic for alarms."
  type        = string
}

variable "engine_version" {
  description = "PostgreSQL version: major only (RDS picks the minor), or major.minor."
  type        = string
}

variable "instance_class" {
  description = "RDS instance class."
  type        = string
}

variable "allocated_storage" {
  description = "Initial storage in GiB. It can grow but never shrink."
  type        = number
}

variable "max_allocated_storage" {
  description = "Storage autoscaling limit in GiB."
  type        = number
}

variable "multi_az" {
  description = "Run a standby in a second availability zone."
  type        = bool
}

variable "backup_retention_days" {
  description = "Days of automated backups (point-in-time recovery window)."
  type        = number
}

variable "deletion_protection" {
  description = "Block deletion, and take a final snapshot on destroy."
  type        = bool
}

variable "performance_insights" {
  description = "Turn on Performance Insights. Not every instance class supports it."
  type        = bool
}
