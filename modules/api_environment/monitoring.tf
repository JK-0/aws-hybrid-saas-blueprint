resource "aws_cloudwatch_log_group" "this" {
  for_each = local.log_groups

  name              = "/${var.name}/${each.key}"
  retention_in_days = each.value.days
}

resource "aws_cloudwatch_log_metric_filter" "app_errors" {
  name           = "${var.name}-app-errors"
  log_group_name = aws_cloudwatch_log_group.this["app"].name
  pattern        = "?ERROR ?CRITICAL"

  metric_transformation {
    namespace     = local.metric_namespace
    name          = "AppErrorLogCount"
    value         = "1"
    default_value = "0"
  }
}

locals {
  alb_dimensions = {
    LoadBalancer = aws_lb.this.arn_suffix
    TargetGroup  = aws_lb_target_group.this.arn_suffix
  }
  server_dimensions = { InstanceId = aws_instance.this.id }

  # "missing" is what an absent data point means: a server that stops
  # reporting is a problem, while no requests at night is not.
  alarms = {
    down = {
      text      = "No healthy server behind the load balancer"
      namespace = "AWS/ApplicationELB", metric = "HealthyHostCount", stat = "Minimum"
      operator  = "LessThanThreshold", threshold = 1, period = 60, periods = 3, breaches = 3
      missing   = "breaching", dimensions = local.alb_dimensions
    }
    latency-p95 = {
      text      = "95th percentile response time above 2 seconds"
      namespace = "AWS/ApplicationELB", metric = "TargetResponseTime", stat = "p95"
      operator  = "GreaterThanThreshold", threshold = 2, period = 300, periods = 3, breaches = 3
      missing   = "notBreaching", dimensions = local.alb_dimensions
    }
    cpu = {
      text      = "CPU above 80%"
      namespace = local.metric_namespace, metric = "cpu_usage_active", stat = "Average"
      operator  = "GreaterThanThreshold", threshold = 80, period = 300, periods = 3, breaches = 3
      missing   = "missing", dimensions = local.server_dimensions
    }
    memory = {
      text      = "Memory above 85%"
      namespace = local.metric_namespace, metric = "mem_used_percent", stat = "Average"
      operator  = "GreaterThanThreshold", threshold = 85, period = 300, periods = 3, breaches = 3
      missing   = "missing", dimensions = local.server_dimensions
    }
    disk = {
      text      = "Root disk more than 80% full"
      namespace = local.metric_namespace, metric = "disk_used_percent", stat = "Average"
      operator  = "GreaterThanThreshold", threshold = 80, period = 300, periods = 1, breaches = 1
      missing   = "missing", dimensions = local.server_dimensions
    }
    app-errors = {
      text      = "More than 10 error lines in 5 minutes"
      namespace = local.metric_namespace, metric = "AppErrorLogCount", stat = "Sum"
      operator  = "GreaterThanThreshold", threshold = 10, period = 300, periods = 1, breaches = 1
      missing   = "notBreaching", dimensions = {}
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "this" {
  for_each = { for key, alarm in local.alarms : key => alarm if var.full_monitoring || key == "down" }

  alarm_name          = "${var.name}-${each.key}"
  alarm_description   = each.value.text
  namespace           = each.value.namespace
  metric_name         = each.value.metric
  dimensions          = each.value.dimensions
  statistic           = startswith(each.value.stat, "p") ? null : each.value.stat
  extended_statistic  = startswith(each.value.stat, "p") ? each.value.stat : null
  period              = each.value.period
  evaluation_periods  = each.value.periods
  datapoints_to_alarm = each.value.breaches
  comparison_operator = each.value.operator
  threshold           = each.value.threshold
  treat_missing_data  = each.value.missing
  alarm_actions       = [var.alarm_topic_arn]
  ok_actions          = [var.alarm_topic_arn]
}

# 5xx from the load balancer itself and from the server, added together.
# Two of three periods must breach, which ignores one-off blips.
resource "aws_cloudwatch_metric_alarm" "errors_5xx" {
  count = var.full_monitoring ? 1 : 0

  alarm_name          = "${var.name}-5xx"
  alarm_description   = "More than 5 server errors in 5 minutes, in 2 of 3 periods"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 5
  evaluation_periods  = 3
  datapoints_to_alarm = 2
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alarm_topic_arn]
  ok_actions          = [var.alarm_topic_arn]

  metric_query {
    id          = "total"
    expression  = "FILL(elb, 0) + FILL(target, 0)"
    label       = "All 5xx"
    return_data = true
  }

  dynamic "metric_query" {
    for_each = { elb = "HTTPCode_ELB_5XX_Count", target = "HTTPCode_Target_5XX_Count" }

    content {
      id = metric_query.key

      metric {
        namespace   = "AWS/ApplicationELB"
        metric_name = metric_query.value
        dimensions  = { LoadBalancer = aws_lb.this.arn_suffix }
        period      = 300
        stat        = "Sum"
      }
    }
  }
}
