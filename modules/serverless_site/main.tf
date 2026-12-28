# One server-side rendered site: HTTP API -> Lambda, with custom domains.
# The Lambda serves the pages and the static assets.


locals {
  function_name = "${var.name}-ssr"
}

# ---------------------------------------------------------------- Lambda

data "archive_file" "placeholder" {
  type        = "zip"
  source_dir  = "${path.module}/placeholder"
  output_path = "${path.root}/.build/${var.name}.zip"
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
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.this.arn}:*"]
  }

  statement {
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.this.arn]
  }
}

resource "aws_iam_role" "this" {
  name               = local.function_name
  assume_role_policy = data.aws_iam_policy_document.trust.json
}

resource "aws_iam_role_policy" "this" {
  name   = "ssr"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.this.json
}

resource "aws_cloudwatch_log_group" "this" {
  name              = "/aws/lambda/${local.function_name}"
  retention_in_days = var.log_retention_days
}

# The value is set outside Terraform, so it never reaches the state file.
resource "aws_secretsmanager_secret" "this" {
  name                    = "${var.name}/site"
  description             = "Runtime secrets of ${var.name}"
  recovery_window_in_days = 7
}

resource "aws_lambda_function" "this" {
  function_name                  = local.function_name
  role                           = aws_iam_role.this.arn
  runtime                        = "nodejs22.x"
  architectures                  = ["arm64"]
  handler                        = var.handler
  layers                         = var.layers
  filename                       = data.archive_file.placeholder.output_path
  source_code_hash               = data.archive_file.placeholder.output_base64sha256
  memory_size                    = var.memory_size
  timeout                        = 15
  reserved_concurrent_executions = var.reserved_concurrency

  environment {
    variables = merge(
      { SITE_SECRET_ID = aws_secretsmanager_secret.this.name },
      var.environment_variables,
    )
  }

  # Terraform owns the function; the site's pipeline owns its code.
  lifecycle {
    ignore_changes = [filename, source_code_hash]
  }

  depends_on = [aws_cloudwatch_log_group.this, aws_iam_role_policy.this]
}

# ----------------------------------------------------------- API Gateway

resource "aws_apigatewayv2_api" "this" {
  name          = local.function_name
  protocol_type = "HTTP"

  # The custom domains are the only way in.
  disable_execute_api_endpoint = true
}

resource "aws_apigatewayv2_integration" "this" {
  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.this.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_authorizer" "ip_allowlist" {
  count = var.ip_restricted ? 1 : 0

  api_id                            = aws_apigatewayv2_api.this.id
  name                              = "ip-allowlist"
  authorizer_type                   = "REQUEST"
  authorizer_uri                    = var.authorizer.invoke_arn
  authorizer_payload_format_version = "2.0"
  enable_simple_responses           = true
  identity_sources                  = ["$context.identity.sourceIp"]
  authorizer_result_ttl_in_seconds  = 300
}

resource "aws_lambda_permission" "authorizer" {
  count = var.ip_restricted ? 1 : 0

  statement_id  = "authorizer-${var.name}"
  action        = "lambda:InvokeFunction"
  function_name = var.authorizer.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/authorizers/${aws_apigatewayv2_authorizer.ip_allowlist[0].id}"
}

resource "aws_apigatewayv2_route" "this" {
  for_each = toset(["ANY /", "ANY /{proxy+}"])

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = each.key
  target             = "integrations/${aws_apigatewayv2_integration.this.id}"
  authorization_type = var.ip_restricted ? "CUSTOM" : "NONE"
  authorizer_id      = one(aws_apigatewayv2_authorizer.ip_allowlist[*].id)
}

resource "aws_apigatewayv2_stage" "this" {
  api_id      = aws_apigatewayv2_api.this.id
  name        = "$default"
  auto_deploy = true

  default_route_settings {
    throttling_rate_limit  = var.throttle.rate
    throttling_burst_limit = var.throttle.burst
  }
}

resource "aws_lambda_permission" "api" {
  statement_id  = "api-gateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.this.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*"
}

# --------------------------------------------------------- Domains + DNS

resource "aws_apigatewayv2_domain_name" "this" {
  for_each = toset(var.hostnames)

  domain_name = each.key

  domain_name_configuration {
    certificate_arn = var.certificate_arn
    endpoint_type   = "REGIONAL"
    security_policy = "TLS_1_2"
  }
}

resource "aws_apigatewayv2_api_mapping" "this" {
  for_each = aws_apigatewayv2_domain_name.this

  api_id      = aws_apigatewayv2_api.this.id
  domain_name = each.value.id
  stage       = aws_apigatewayv2_stage.this.id
}

resource "aws_route53_record" "this" {
  for_each = aws_apigatewayv2_domain_name.this

  zone_id = var.zone_id
  name    = each.key
  type    = "A"

  alias {
    name                   = each.value.domain_name_configuration[0].target_domain_name
    zone_id                = each.value.domain_name_configuration[0].hosted_zone_id
    evaluate_target_health = false
  }
}

# --------------------------------------------------------------- Warm-up

resource "aws_cloudwatch_event_rule" "warm_up" {
  count = var.warm_up ? 1 : 0

  name                = "${var.name}-warm-up"
  description         = "Keeps one ${local.function_name} instance warm"
  schedule_expression = "rate(5 minutes)"
}

resource "aws_cloudwatch_event_target" "warm_up" {
  count = var.warm_up ? 1 : 0

  rule  = aws_cloudwatch_event_rule.warm_up[0].name
  arn   = aws_lambda_function.this.arn
  input = var.warm_up_event
}

resource "aws_lambda_permission" "warm_up" {
  count = var.warm_up ? 1 : 0

  statement_id  = "warm-up"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.this.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.warm_up[0].arn
}

# ---------------------------------------------------------------- Alarms

locals {
  alarms = {
    api-5xx = {
      text      = "10 or more 5xx responses in 5 minutes"
      namespace = "AWS/ApiGateway", metric = "5xx", stat = "Sum", threshold = 10
      periods   = 1, dimensions = { ApiId = aws_apigatewayv2_api.this.id }
    }
    api-latency-p95 = {
      text      = "95th percentile latency of 3 seconds or more"
      namespace = "AWS/ApiGateway", metric = "Latency", stat = "p95", threshold = 3000
      periods   = 3, dimensions = { ApiId = aws_apigatewayv2_api.this.id }
    }
    lambda-errors = {
      text      = "5 or more function errors in 5 minutes"
      namespace = "AWS/Lambda", metric = "Errors", stat = "Sum", threshold = 5
      periods   = 1, dimensions = { FunctionName = aws_lambda_function.this.function_name }
    }
    lambda-throttles = {
      text      = "${var.throttle_alarm_threshold} or more throttled requests in 5 minutes"
      namespace = "AWS/Lambda", metric = "Throttles", stat = "Sum", threshold = var.throttle_alarm_threshold
      periods   = 1, dimensions = { FunctionName = aws_lambda_function.this.function_name }
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "this" {
  for_each = local.alarms

  alarm_name          = "${var.name}-${each.key}"
  alarm_description   = each.value.text
  namespace           = each.value.namespace
  metric_name         = each.value.metric
  dimensions          = each.value.dimensions
  statistic           = startswith(each.value.stat, "p") ? null : each.value.stat
  extended_statistic  = startswith(each.value.stat, "p") ? each.value.stat : null
  period              = 300
  evaluation_periods  = each.value.periods
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = each.value.threshold
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alarm_topic_arn]
  ok_actions          = [var.alarm_topic_arn]
}
