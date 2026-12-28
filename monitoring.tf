data "aws_caller_identity" "current" {}

resource "aws_sns_topic" "alarms" {
  name = "${var.project}-alarms"
}

# CloudWatch alarms and AWS Budgets of this account may publish.
data "aws_iam_policy_document" "alarms" {
  statement {
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alarms.arn]

    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com", "budgets.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_sns_topic_policy" "alarms" {
  arn    = aws_sns_topic.alarms.arn
  policy = data.aws_iam_policy_document.alarms.json
}

resource "aws_sns_topic_subscription" "alarms" {
  topic_arn = aws_sns_topic.alarms.arn
  protocol  = "email"
  endpoint  = var.alarm_email
}

# ------------------------------------------------- External uptime checks

locals {
  uptime_checks = { for key, env in var.api_environments : key => env if env.uptime_check }
}

resource "aws_route53_health_check" "api" {
  for_each = local.uptime_checks

  type              = "HTTPS"
  fqdn              = "${each.value.subdomain}.${var.domain_name}"
  port              = 443
  resource_path     = each.value.health_check_path
  request_interval  = 30
  failure_threshold = 3

  tags = { Name = "${var.project}-${each.key}" }
}

resource "aws_sns_topic" "uptime" {
  count    = length(local.uptime_checks) > 0 ? 1 : 0
  provider = aws.us_east_1

  name = "${var.project}-uptime"
}

resource "aws_sns_topic_subscription" "uptime" {
  count    = length(local.uptime_checks) > 0 ? 1 : 0
  provider = aws.us_east_1

  topic_arn = aws_sns_topic.uptime[0].arn
  protocol  = "email"
  endpoint  = var.alarm_email
}

resource "aws_cloudwatch_metric_alarm" "uptime" {
  for_each = local.uptime_checks
  provider = aws.us_east_1

  alarm_name          = "${var.project}-${each.key}-uptime"
  alarm_description   = "The API does not answer from outside AWS"
  namespace           = "AWS/Route53"
  metric_name         = "HealthCheckStatus"
  dimensions          = { HealthCheckId = aws_route53_health_check.api[each.key].id }
  statistic           = "Minimum"
  period              = 60
  evaluation_periods  = 2
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  treat_missing_data  = "breaching"
  alarm_actions       = [aws_sns_topic.uptime[0].arn]
  ok_actions          = [aws_sns_topic.uptime[0].arn]
}

# ----------------------------------------------------------------- Budget

# Activate "project" as a cost allocation tag in Billing, or this stays at 0.
resource "aws_budgets_budget" "monthly" {
  count = var.monthly_budget_usd > 0 ? 1 : 0

  name         = "${var.project}-monthly"
  budget_type  = "COST"
  time_unit    = "MONTHLY"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"

  cost_filter {
    name   = "TagKeyValue"
    values = [format("user:project$%s", var.project)]
  }

  dynamic "notification" {
    for_each = { ACTUAL = 80, FORECASTED = 100 }

    content {
      notification_type         = notification.key
      threshold                 = notification.value
      threshold_type            = "PERCENTAGE"
      comparison_operator       = "GREATER_THAN"
      subscriber_sns_topic_arns = [aws_sns_topic.alarms.arn]
    }
  }

  depends_on = [aws_sns_topic_policy.alarms]
}
