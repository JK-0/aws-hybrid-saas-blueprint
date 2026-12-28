# One Lambda authorizer shared by every restricted site. The allowed addresses
# live in SSM, so changing them needs no deploy.

locals {
  parameter_name = "/${var.name}/allowed-ips"
}

resource "aws_ssm_parameter" "allowed_ips" {
  name        = local.parameter_name
  description = "Comma-separated IPv4/IPv6 addresses or CIDR ranges"
  type        = "String"
  value       = join(",", var.initial_allowed_cidrs)

  # Edited by hand after creation.
  lifecycle {
    ignore_changes = [value]
  }
}

data "archive_file" "this" {
  type        = "zip"
  source_dir  = "${path.module}/src"
  output_path = "${path.root}/.build/${var.name}-ip-allowlist.zip"
}

data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "this" {
  statement {
    actions   = ["ssm:GetParameter"]
    resources = [aws_ssm_parameter.allowed_ips.arn]
  }

  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.this.arn}:*"]
  }
}

resource "aws_iam_role" "this" {
  name               = "${var.name}-ip-allowlist"
  assume_role_policy = data.aws_iam_policy_document.trust.json
}

resource "aws_iam_role_policy" "this" {
  name   = "ip-allowlist"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.this.json
}

resource "aws_cloudwatch_log_group" "this" {
  name              = "/aws/lambda/${var.name}-ip-allowlist"
  retention_in_days = 7
}

resource "aws_lambda_function" "this" {
  function_name    = "${var.name}-ip-allowlist"
  role             = aws_iam_role.this.arn
  runtime          = "nodejs22.x"
  architectures    = ["arm64"]
  handler          = "index.handler"
  filename         = data.archive_file.this.output_path
  source_code_hash = data.archive_file.this.output_base64sha256
  memory_size      = 128
  timeout          = 5

  environment {
    variables = { PARAMETER_NAME = local.parameter_name }
  }

  depends_on = [aws_cloudwatch_log_group.this, aws_iam_role_policy.this]
}
