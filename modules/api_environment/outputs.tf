output "url" {
  description = "Public URL."
  value       = "https://${var.hostname}"
}

output "instance_id" {
  description = "EC2 instance ID, the target of SSM deploys and sessions."
  value       = aws_instance.this.id
}

output "instance_arn" {
  description = "EC2 instance ARN."
  value       = aws_instance.this.arn
}

output "outbound_ip" {
  description = "Fixed address of the server's outbound traffic."
  value       = aws_eip.this.public_ip
}

output "security_group_id" {
  description = "Security group of the server."
  value       = aws_security_group.server.id
}

output "secret_name" {
  description = "Secrets Manager secret to fill with the application's configuration."
  value       = aws_secretsmanager_secret.app.name
}

output "media_bucket" {
  description = "Media bucket name."
  value       = aws_s3_bucket.media.bucket
}
