output "endpoint" {
  description = "Host and port."
  value       = aws_db_instance.this.endpoint
}

output "admin_secret_arn" {
  description = "Secrets Manager secret holding the rotating admin password."
  value       = one(aws_db_instance.this.master_user_secret[*].secret_arn)
}
