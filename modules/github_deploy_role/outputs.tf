output "arn" {
  description = "Role ARN, for the AWS_DEPLOY_ROLE_ARN variable of the GitHub Environment."
  value       = aws_iam_role.this.arn
}
