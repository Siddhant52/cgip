output "vpc_id" {
  value = aws_vpc.main.id
}

output "subnet_ids" {
  value = aws_subnet.public[*].id
}

output "worker_sg_id" {
  value = aws_security_group.worker.id
}

output "uploads_bucket" {
  value = aws_s3_bucket.uploads.bucket
}

output "results_bucket" {
  value = aws_s3_bucket.results.bucket
}

output "models_bucket" {
  value = aws_s3_bucket.models.bucket
}

output "jobs_table" {
  value = aws_dynamodb_table.jobs.name
}

output "quotas_table" {
  value = aws_dynamodb_table.quotas.name
}

output "jobs_queue_url" {
  value = aws_sqs_queue.jobs.url
}

output "dlq_url" {
  value = aws_sqs_queue.dlq.url
}

output "worker_role_arn" {
  value = aws_iam_role.worker.arn
}

output "exec_role_arn" {
  value = aws_iam_role.ecs_exec.arn
}

output "ecr_repo_url" {
  value = aws_ecr_repository.worker.repository_url
}

output "log_group" {
  value = aws_cloudwatch_log_group.worker.name
}

output "alarm_topic_arn" {
  value = aws_sns_topic.alarms.arn
}

output "ecs_cluster_name" {
  value = aws_ecs_cluster.main.name
}

output "ecs_service_name" {
  value = aws_ecs_service.worker.name
}

output "task_definition_arn" {
  value = aws_ecs_task_definition.worker.arn
}

output "user_pool_id" {
  value = aws_cognito_user_pool.main.id
}

output "user_pool_client_id" {
  value = aws_cognito_user_pool_client.cli.id
}

output "user_pool_issuer" {
  value = "https://cognito-idp.${var.region}.amazonaws.com/${aws_cognito_user_pool.main.id}"
}

output "api_url" {
  value = aws_apigatewayv2_api.main.api_endpoint
}

output "submit_lambda_arn" {
  value = aws_lambda_function.submit.arn
}

output "status_lambda_arn" {
  value = aws_lambda_function.status.arn
}

output "dashboard_name" {
  value = aws_cloudwatch_dashboard.main.dashboard_name
}

output "dlq_alarm_name" {
  value = aws_cloudwatch_metric_alarm.dlq_not_empty.alarm_name
}

output "api_5xx_alarm_name" {
  value = aws_cloudwatch_metric_alarm.api_5xx.alarm_name
}

output "github_deploy_role_arn" {
  value = aws_iam_role.github_deploy.arn
}

output "ui_url" {
  value = "https://${aws_cloudfront_distribution.ui.domain_name}"
}
