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

# ---------- onboarding (Cognito Post-Confirmation trigger) ----------
data "archive_file" "onboarding" {
  type        = "zip"
  source_file = "${path.module}/../services/api/onboarding.py"
  output_path = "${path.module}/.build/onboarding.zip"
}

resource "aws_iam_role" "onboarding_lambda" {
  name = "${local.name}-onboarding-lambda-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "onboarding_lambda" {
  name = "${local.name}-onboarding-lambda-policy"
  role = aws_iam_role.onboarding_lambda.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "Logs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:aws:logs:${var.region}:*:log-group:/aws/lambda/${local.name}-onboarding*"
      },
      {
        Sid      = "UpdateUserAttrs"
        Effect   = "Allow"
        Action   = ["cognito-idp:AdminUpdateUserAttributes"]
        Resource = aws_cognito_user_pool.main.arn
      }
    ]
  })
}

resource "aws_lambda_function" "onboarding" {
  filename         = data.archive_file.onboarding.output_path
  source_code_hash = data.archive_file.onboarding.output_base64sha256
  function_name    = "${local.name}-onboarding"
  role             = aws_iam_role.onboarding_lambda.arn
  handler          = "onboarding.handler"
  runtime          = "python3.12"
  timeout          = 10
  memory_size      = 128


}

resource "aws_lambda_permission" "onboarding" {
  statement_id  = "AllowCognitoInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.onboarding.function_name
  principal     = "cognito-idp.amazonaws.com"
  source_arn    = aws_cognito_user_pool.main.arn
}

# ---------- usage endpoint ----------
data "archive_file" "usage" {
  type        = "zip"
  source_file = "${path.module}/../services/api/usage.py"
  output_path = "${path.module}/.build/usage.zip"
}

resource "aws_iam_role" "usage_lambda" {
  name = "${local.name}-usage-lambda-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "usage_lambda" {
  name = "${local.name}-usage-lambda-policy"
  role = aws_iam_role.usage_lambda.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "Logs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:aws:logs:${var.region}:*:log-group:/aws/lambda/${local.name}-usage*"
      },
      {
        Sid      = "QuotasRead"
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem"]
        Resource = aws_dynamodb_table.quotas.arn
      }
    ]
  })
}

resource "aws_lambda_function" "usage" {
  filename         = data.archive_file.usage.output_path
  source_code_hash = data.archive_file.usage.output_base64sha256
  function_name    = "${local.name}-usage"
  role             = aws_iam_role.usage_lambda.arn
  handler          = "usage.handler"
  runtime          = "python3.12"
  timeout          = 10
  memory_size      = 128

  environment {
    variables = {
      QUOTAS_TABLE = aws_dynamodb_table.quotas.name
      QUOTA_LIMIT  = tostring(var.quota_limit)
    }
  }
}


data "archive_file" "upload_url" {
  type        = "zip"
  source_file = "${path.module}/../services/api/upload_url.py"
  output_path = "${path.module}/.build/upload_url.zip"
}

resource "aws_iam_role" "upload_url_lambda" {
  name = "${local.name}-upload-url-lambda-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "upload_url_lambda" {
  name = "${local.name}-upload-url-lambda-policy"
  role = aws_iam_role.upload_url_lambda.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "Logs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:aws:logs:${var.region}:*:log-group:/aws/lambda/${local.name}-upload-url*"
      },
      {
        Sid      = "PutUploads"
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = "${aws_s3_bucket.uploads.arn}/*"
      }
    ]
  })
}

resource "aws_lambda_function" "upload_url" {
  filename         = data.archive_file.upload_url.output_path
  source_code_hash = data.archive_file.upload_url.output_base64sha256
  function_name    = "${local.name}-upload-url"
  role             = aws_iam_role.upload_url_lambda.arn
  handler          = "upload_url.handler"
  runtime          = "python3.12"
  timeout          = 10
  memory_size      = 128

  environment {
    variables = {
      UPLOADS_BUCKET = aws_s3_bucket.uploads.bucket
    }
  }
}
