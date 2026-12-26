resource "aws_s3_bucket" "ui" {
  bucket        = "${local.name}-ui-${var.suffix}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "ui" {
  bucket                  = aws_s3_bucket.ui.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_cloudfront_origin_access_control" "ui" {
  name                              = "${local.name}-ui-oac"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_distribution" "ui" {
  enabled             = true
  is_ipv6_enabled     = true
  default_root_object = "index.html"
  price_class         = "PriceClass_100"

  origin {
    domain_name              = aws_s3_bucket.ui.bucket_regional_domain_name
    origin_id                = "s3-ui"
    origin_access_control_id = aws_cloudfront_origin_access_control.ui.id
  }

  default_cache_behavior {
    target_origin_id       = "s3-ui"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD", "OPTIONS"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    forwarded_values {
      query_string = false
      cookies { forward = "none" }
    }
  }

  restrictions {
    geo_restriction { restriction_type = "none" }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }
}

resource "aws_s3_bucket_policy" "ui" {
  bucket = aws_s3_bucket.ui.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowCloudFrontServicePrincipal"
      Effect    = "Allow"
      Principal = { Service = "cloudfront.amazonaws.com" }
      Action    = "s3:GetObject"
      Resource  = "${aws_s3_bucket.ui.arn}/*"
      Condition = {
        StringEquals = {
          "AWS:SourceArn" = aws_cloudfront_distribution.ui.arn
        }
      }
    }]
  })
}

resource "aws_s3_object" "ui_index" {
  bucket       = aws_s3_bucket.ui.id
  key          = "index.html"
  content_type = "text/html"
  content = replace(
    replace(
      replace(
        file("${path.module}/../ui/index.html"),
        "__REGION__", var.region
      ),
      "__CLIENT_ID__", aws_cognito_user_pool_client.cli.id
    ),
    "__API_URL__", aws_apigatewayv2_api.main.api_endpoint
  )
  etag = md5(replace(
    replace(
      replace(
        file("${path.module}/../ui/index.html"),
        "__REGION__", var.region
      ),
      "__CLIENT_ID__", aws_cognito_user_pool_client.cli.id
    ),
    "__API_URL__", aws_apigatewayv2_api.main.api_endpoint
  ))
}
