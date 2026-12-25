# --- Dead-letter queue: failed jobs land here after 3 receives ---
resource "aws_sqs_queue" "dlq" {
  name                      = "${local.name}-jobs-dlq"
  message_retention_seconds = 1209600 # 14 days
  tags                      = { Name = "${local.name}-jobs-dlq" }
}

# --- Jobs queue: worker long-polls this ---
resource "aws_sqs_queue" "jobs" {
  name                       = "${local.name}-jobs"
  visibility_timeout_seconds = 120 # must exceed worker max processing time
  receive_wait_time_seconds  = 20  # long polling (cuts empty receives)
  message_retention_seconds  = 86400
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = 3
  })
  tags = { Name = "${local.name}-jobs" }
}
