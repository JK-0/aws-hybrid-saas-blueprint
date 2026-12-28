# One API environment: load balancer, server, bucket, secret and DNS record.

data "aws_region" "current" {}

data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

locals {
  log_groups = {
    app          = { path = "/var/log/app/app.log", days = var.log_retention_days }
    worker       = { path = "/var/log/app/worker.log", days = var.log_retention_days }
    scheduler    = { path = "/var/log/app/scheduler.log", days = var.log_retention_days }
    nginx-access = { path = "/var/log/nginx/app_access.log", days = var.log_retention_days }
    nginx-error  = { path = "/var/log/nginx/app_error.log", days = var.log_retention_days }
  }

  metric_namespace = "${var.name}/server"

  agent_config = templatefile("${path.module}/templates/cloudwatch-agent.json.tftpl", {
    region     = data.aws_region.current.region
    namespace  = local.metric_namespace
    log_groups = { for key, group in local.log_groups : aws_cloudwatch_log_group.this[key].name => group.path }
  })
}

# ---------------------------------------------------------------- Server

resource "aws_security_group" "server" {
  name        = "${var.name}-server"
  description = "HTTP from the load balancer only"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-server" }
}

resource "aws_vpc_security_group_ingress_rule" "http" {
  security_group_id            = aws_security_group.server.id
  description                  = "HTTP from the load balancer"
  referenced_security_group_id = var.alb_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}

resource "aws_vpc_security_group_ingress_rule" "ssh" {
  for_each = toset(var.ssh_cidrs)

  security_group_id = aws_security_group.server.id
  description       = "SSH from an admin address"
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
}

resource "aws_vpc_security_group_egress_rule" "server" {
  security_group_id = aws_security_group.server.id
  description       = "All outbound"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# The load balancer group has no other outbound rule.
resource "aws_vpc_security_group_egress_rule" "alb_to_server" {
  security_group_id            = var.alb_security_group_id
  description                  = "HTTP to ${var.name}"
  referenced_security_group_id = aws_security_group.server.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}

resource "aws_instance" "this" {
  ami                         = data.aws_ssm_parameter.ubuntu.insecure_value
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_ids[0]
  vpc_security_group_ids      = [aws_security_group.server.id]
  iam_instance_profile        = aws_iam_instance_profile.this.name
  key_name                    = var.key_name
  associate_public_ip_address = true
  disable_api_termination     = var.deletion_protection
  user_data_base64 = base64gzip(templatefile("${path.module}/templates/user-data.sh.tftpl", {
    server_name  = var.hostname
    health_path  = var.health_check_path
    idle_timeout = var.idle_timeout
    agent_config = local.agent_config
    region       = data.aws_region.current.region
    secret_id    = aws_secretsmanager_secret.app.name
    bucket       = aws_s3_bucket.media.bucket
  }))

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = var.root_volume_size
    encrypted   = true
    tags        = { Name = var.name, Backup = var.backup_tag }
  }

  tags = { Name = var.name }

  # New Ubuntu images and bootstrap edits must not replace a running server.
  # To rebuild on purpose: terraform apply -replace='...aws_instance.this'
  lifecycle {
    ignore_changes = [ami, user_data_base64, associate_public_ip_address]
  }

  depends_on = [aws_iam_role_policy_attachment.managed]
}

# A fixed outbound address, for partners that allowlist by IP.
resource "aws_eip" "this" {
  domain   = "vpc"
  instance = aws_instance.this.id

  tags = { Name = var.name }
}

# --------------------------------------------------------- Load balancer

resource "aws_lb" "this" {
  name                       = var.name
  load_balancer_type         = "application"
  security_groups            = [var.alb_security_group_id]
  subnets                    = var.subnet_ids
  idle_timeout               = var.idle_timeout
  drop_invalid_header_fields = true
  enable_deletion_protection = var.deletion_protection
}

resource "aws_lb_target_group" "this" {
  name                 = var.name
  vpc_id               = var.vpc_id
  port                 = 80
  protocol             = "HTTP"
  deregistration_delay = 30

  health_check {
    path                = var.health_check_path
    matcher             = "200"
    interval            = 30
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

resource "aws_lb_target_group_attachment" "this" {
  target_group_arn = aws_lb_target_group.this.arn
  target_id        = aws_instance.this.id
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"

    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.this.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-Res-PQ-2025-09"
  certificate_arn   = var.certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this.arn
  }
}

resource "aws_route53_record" "this" {
  zone_id = var.zone_id
  name    = var.hostname
  type    = "A"

  alias {
    name                   = aws_lb.this.dns_name
    zone_id                = aws_lb.this.zone_id
    evaluate_target_health = true
  }
}

# ---------------------------------------------------- Storage and secret

resource "aws_s3_bucket" "media" {
  bucket_prefix = "${var.name}-media-"
  force_destroy = !var.deletion_protection
}

resource "aws_s3_bucket_public_access_block" "media" {
  bucket = aws_s3_bucket.media.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "media" {
  bucket = aws_s3_bucket.media.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "media" {
  bucket = aws_s3_bucket.media.id

  rule {
    id     = "clean-up"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.media]
}

# Terraform creates the empty secret. Its value is set outside Terraform so
# that it never reaches the state file.
resource "aws_secretsmanager_secret" "app" {
  name                    = "${var.name}/app"
  description             = "Runtime configuration of ${var.name}"
  recovery_window_in_days = var.deletion_protection ? 30 : 0
}
