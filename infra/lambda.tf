# ---------- archive source files ----------
data "archive_file" "submit" {
  type        = "zip"
  source_file = "${path.module}/../services/api/submit.py"
  output_path = "${path.module}/.build/submit.zip"
}

data "archive_file" "status" {
  type        = "zip"
  source_file = "${path.module}/../services/api/status.py"
  output_path = "${path.module}/.build/status.zip"
}

# ---------- submit Lambda IAM ----------
resource "aws_iam_role" "submit_lambda" {
  name = "${local.name}-submit-lambda-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "submit_lambda" {
  name = "${local.name}-submit-lambda-policy"
  role = aws_iam_role.submit_lambda.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "Logs"
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:${var.region}:*:log-group:/aws/lambda/${local.name}-submit*"
      },
      {
        Sid      = "QuotaUpdate"
        Effect   = "Allow"
        Action   = ["dynamodb:UpdateItem"]
        Resource = aws_dynamodb_table.quotas.arn
      },
      {
        Sid      = "JobsRead"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem"]
        Resource = aws_dynamodb_table.jobs.arn
      },
      {
        Sid      = "JobsWrite"
        Effect   = "Allow"
        Action   = ["dynamodb:PutItem"]
        Resource = aws_dynamodb_table.jobs.arn
      },
      {
        Sid      = "SendQueue"
        Effect   = "Allow"
        Action   = ["sqs:SendMessage"]
        Resource = aws_sqs_queue.jobs.arn
      }
    ]
  })
}

# ---------- status Lambda IAM ----------
resource "aws_iam_role" "status_lambda" {
  name = "${local.name}-status-lambda-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "status_lambda" {
  name = "${local.name}-status-lambda-policy"
  role = aws_iam_role.status_lambda.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "Logs"
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:${var.region}:*:log-group:/aws/lambda/${local.name}-status*"
      },
      {
        Sid      = "JobsRead"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem"]
        Resource = aws_dynamodb_table.jobs.arn
      },
      {
        Sid      = "ResultsRead"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "${aws_s3_bucket.results.arn}/*"
      }
    ]
  })
}

# ---------- Lambda functions ----------
resource "aws_lambda_function" "submit" {
  filename         = data.archive_file.submit.output_path
  source_code_hash = data.archive_file.submit.output_base64sha256
  function_name    = "${local.name}-submit"
  role             = aws_iam_role.submit_lambda.arn
  handler          = "submit.handler"
  runtime          = "python3.12"
  timeout          = 10
  memory_size      = 128

  environment {
    variables = {
      JOBS_TABLE   = aws_dynamodb_table.jobs.name
      QUOTAS_TABLE = aws_dynamodb_table.quotas.name
      QUEUE_URL    = aws_sqs_queue.jobs.url
      QUOTA_LIMIT  = tostring(var.quota_limit)
    }
  }
}

resource "aws_lambda_function" "status" {
  filename         = data.archive_file.status.output_path
  source_code_hash = data.archive_file.status.output_base64sha256
  function_name    = "${local.name}-status"
  role             = aws_iam_role.status_lambda.arn
  handler          = "status.handler"
  runtime          = "python3.12"
  timeout          = 10
  memory_size      = 128

  environment {
    variables = {
      JOBS_TABLE     = aws_dynamodb_table.jobs.name
      RESULTS_BUCKET = aws_s3_bucket.results.bucket
    }
  }
}
