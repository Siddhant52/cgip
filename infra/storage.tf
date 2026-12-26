# --- S3 buckets: uploads, results, models ---
resource "aws_s3_bucket" "uploads" {
  bucket        = "${local.name}-uploads-${var.suffix}"
  force_destroy = true
  tags          = { Name = "${local.name}-uploads" }
}

resource "aws_s3_bucket" "results" {
  bucket        = "${local.name}-results-${var.suffix}"
  force_destroy = true
  tags          = { Name = "${local.name}-results" }
}

resource "aws_s3_bucket" "models" {
  bucket        = "${local.name}-models-${var.suffix}"
  force_destroy = true
  tags          = { Name = "${local.name}-models" }
}

# Block all public access on all three buckets
resource "aws_s3_bucket_public_access_block" "all" {
  for_each = {
    uploads = aws_s3_bucket.uploads.id
    results = aws_s3_bucket.results.id
    models  = aws_s3_bucket.models.id
  }
  bucket                  = each.value
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Server-side encryption (AES256) on all three
resource "aws_s3_bucket_server_side_encryption_configuration" "all" {
  for_each = {
    uploads = aws_s3_bucket.uploads.id
    results = aws_s3_bucket.results.id
    models  = aws_s3_bucket.models.id
  }
  bucket = each.value
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Uploads expire after 1 day (dev cost control)
resource "aws_s3_bucket_lifecycle_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  rule {
    id     = "expire-uploads"
    status = "Enabled"
    filter {}
    expiration { days = 1 }
  }
}


resource "aws_s3_bucket_cors_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id
  cors_rule {
    allowed_headers = ["*"]
    allowed_methods = ["PUT", "GET"]
    allowed_origins = ["*"]
    expose_headers  = ["ETag"]
    max_age_seconds = 3000
  }
}
