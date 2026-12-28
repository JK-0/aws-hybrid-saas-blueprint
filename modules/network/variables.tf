variable "name" {
  description = "Prefix for resource names."
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR block. Split into /20-sized subnets when it is a /16."
  type        = string
}

variable "availability_zones" {
  description = "Availability zones to use (2 to 8)."
  type        = list(string)

  validation {
    condition     = length(var.availability_zones) >= 2 && length(var.availability_zones) <= 8
    error_message = "Use between 2 and 8 availability zones; the ALB and the DB subnet group need at least 2."
  }
}
