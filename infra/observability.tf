# --- CloudWatch log group for the worker ---
resource "aws_cloudwatch_log_group" "worker" {
  name              = "/aws/ecs/${local.name}-worker"
  retention_in_days = 7
}

# --- SNS topic for alarms + email subscription ---
resource "aws_sns_topic" "alarms" {
  name = "${local.name}-alarms"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alarms.arn
  protocol  = "email"
  endpoint  = var.alarm_email
}
