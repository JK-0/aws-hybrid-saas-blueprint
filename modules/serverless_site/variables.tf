variable "name" {
  description = "Prefix for the site's resource names."
  type        = string
}

variable "hostnames" {
  description = "Hostnames that serve the site."
  type        = list(string)
}

variable "zone_id" {
  description = "Route 53 zone of the hostnames."
  type        = string
}

variable "certificate_arn" {
  description = "ACM certificate, in the same region, that covers every hostname."
  type        = string
}

variable "alarm_topic_arn" {
  description = "SNS topic for alarms."
  type        = string
}

variable "handler" {
  description = "Lambda handler. Use run.sh with the Lambda Web Adapter."
  type        = string
}

variable "layers" {
  description = "Lambda layer ARNs, such as the Lambda Web Adapter."
  type        = list(string)
}

variable "environment_variables" {
  description = "Non-secret environment variables."
  type        = map(string)
}

variable "memory_size" {
  description = "Lambda memory in MB. CPU grows with it."
  type        = number
}

variable "reserved_concurrency" {
  description = "Upper limit on concurrent executions, and so on cost. -1 means no limit."
  type        = number
}

variable "throttle" {
  description = "API Gateway requests per second, and burst."
  type = object({
    rate  = number
    burst = number
  })
}

variable "throttle_alarm_threshold" {
  description = "Throttled requests in 5 minutes that raise the alarm."
  type        = number
}

variable "ip_restricted" {
  description = "Allow only the addresses in the shared allowlist."
  type        = bool
}

variable "authorizer" {
  description = "Outputs of the ip_allowlist module. Required when ip_restricted is true."
  type = object({
    function_name = string
    invoke_arn    = string
  })
  default = null
}

variable "warm_up" {
  description = "Invoke the function every 5 minutes to avoid most cold starts."
  type        = bool
}

variable "warm_up_event" {
  description = "JSON event sent by the warm-up schedule."
  type        = string
  default     = "{\"source\":\"warm-up\"}"
}

variable "log_retention_days" {
  description = "Retention of the function's logs."
  type        = number
}
