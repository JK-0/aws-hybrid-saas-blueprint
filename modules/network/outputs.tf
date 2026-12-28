output "vpc_id" {
  description = "VPC ID."
  value       = aws_vpc.this.id
}

output "public_subnet_ids" {
  description = "Public subnet IDs, in availability zone order."
  value       = [for az in var.availability_zones : aws_subnet.public[az].id]
}

output "isolated_subnet_ids" {
  description = "Isolated (database) subnet IDs, in availability zone order."
  value       = [for az in var.availability_zones : aws_subnet.isolated[az].id]
}

output "alb_security_group_id" {
  description = "Security group shared by the public load balancers."
  value       = aws_security_group.alb.id
}
