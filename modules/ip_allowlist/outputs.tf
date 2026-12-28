output "function_name" {
  description = "Authorizer function name."
  value       = aws_lambda_function.this.function_name
}

output "invoke_arn" {
  description = "ARN that API Gateway uses to call the authorizer."
  value       = aws_lambda_function.this.invoke_arn
}

output "parameter_name" {
  description = "SSM parameter that holds the allowed addresses."
  value       = aws_ssm_parameter.allowed_ips.name
}
