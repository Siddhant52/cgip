# --- DynamoDB: jobs (job metadata, TTL + PITR) ---
resource "aws_dynamodb_table" "jobs" {
  name         = "${local.name}-jobs"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "job_id"

  attribute {
    name = "job_id"
    type = "S"
  }

  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }

  point_in_time_recovery {
    enabled = true
  }

  tags = { Name = "${local.name}-jobs" }
}

# --- DynamoDB: quotas (per tenant per day counters) ---
resource "aws_dynamodb_table" "quotas" {
  name         = "${local.name}-quotas"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "tenant_id"
  range_key    = "day"

  attribute {
    name = "tenant_id"
    type = "S"
  }

  attribute {
    name = "day"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }

  tags = { Name = "${local.name}-quotas" }
}
