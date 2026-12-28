output "urls" {
  description = "Public URLs."
  value       = [for host in var.hostnames : "https://${host}"]
}

output "function_name" {
  description = "Lambda function that the site's pipeline updates."
  value       = aws_lambda_function.this.function_name
}

output "function_arn" {
  description = "Lambda function ARN."
  value       = aws_lambda_function.this.arn
}

output "secret_name" {
  description = "Secrets Manager secret to fill with the site's runtime secrets."
  value       = aws_secretsmanager_secret.this.name
}
