# One certificate for the bare domain and every first-level subdomain.
resource "aws_acm_certificate" "this" {
  domain_name               = var.domain_name
  subject_alternative_names = ["*.${var.domain_name}"]
  validation_method         = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

# The bare domain and the wildcard share one validation record.
resource "aws_route53_record" "certificate" {
  zone_id         = data.aws_route53_zone.this.zone_id
  name            = one(distinct([for o in aws_acm_certificate.this.domain_validation_options : o.resource_record_name]))
  type            = one(distinct([for o in aws_acm_certificate.this.domain_validation_options : o.resource_record_type]))
  records         = distinct([for o in aws_acm_certificate.this.domain_validation_options : o.resource_record_value])
  ttl             = 300
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "this" {
  certificate_arn         = aws_acm_certificate.this.arn
  validation_record_fqdns = [aws_route53_record.certificate.fqdn]
}

# Email: verify the domain in SES by signing with DKIM.
resource "aws_ses_domain_identity" "this" {
  domain = var.domain_name
}

resource "aws_ses_domain_dkim" "this" {
  domain = aws_ses_domain_identity.this.domain
}

resource "aws_route53_record" "dkim" {
  count = 3 # SES always issues three tokens.

  zone_id = data.aws_route53_zone.this.zone_id
  name    = "${aws_ses_domain_dkim.this.dkim_tokens[count.index]}._domainkey.${var.domain_name}"
  type    = "CNAME"
  ttl     = 300
  records = ["${aws_ses_domain_dkim.this.dkim_tokens[count.index]}.dkim.amazonses.com"]
}
