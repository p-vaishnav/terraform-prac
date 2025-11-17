terraform {
  required_version = ">= 1.4.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = ">= 2.4.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# --- Lambda execution role ---
data "aws_iam_policy_document" "lambda_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda_exec" {
  name               = "cities-lambda-exec"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_role_policy_attachment" "lambda_basic" {
  role       = aws_iam_role.lambda_exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# --- Inline Lambda code (Node.js) zipped at plan/apply ---
data "archive_file" "lambda_zip" {
  type        = "zip"
  output_path = "${path.module}/lambda.zip"

  # index.mjs
  source {
    filename = "index.mjs"
    content  = <<-JS
      export const handler = async (event) => {
        const cities = [
          { state: "MH", city: "Pune" },
          { state: "MH", city: "Mumbai" },
          { state: "MH", city: "Nagpur" },
          { state: "KA", city: "Bengaluru" },
          { state: "DL", city: "New Delhi" }
        ];

        return {
          statusCode: 200,
          headers: {
            "Content-Type": "application/json",
            "Cache-Control": "public, max-age=60"
          },
          body: JSON.stringify(cities)
        };
      };
    JS
  }

  # package.json to ensure ESM is recognized
  source {
    filename = "package.json"
    content  = <<-JSON
      {
        "type": "module"
      }
    JSON
  }
}

# --- Lambda function ---
resource "aws_lambda_function" "cities" {
  function_name    = "cities-list"
  role             = aws_iam_role.lambda_exec.arn
  filename         = data.archive_file.lambda_zip.output_path
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256

  handler       = "index.handler"
  runtime       = "nodejs20.x"
  timeout       = 5
  architectures = ["arm64"] # optional (cheaper on Graviton)
}

# --- HTTP API Gateway (v2) ---
resource "aws_apigatewayv2_api" "http_api" {
  name          = "cities-http-api"
  protocol_type = "HTTP"

  cors_configuration {
    allow_origins = ["*"]
    allow_methods = ["GET", "OPTIONS"]
    allow_headers = ["*"]
  }
}

resource "aws_apigatewayv2_integration" "lambda_proxy" {
  api_id                 = aws_apigatewayv2_api.http_api.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.cities.invoke_arn
  payload_format_version = "2.0"
  timeout_milliseconds   = 30000
}

resource "aws_apigatewayv2_route" "get_cities" {
  api_id    = aws_apigatewayv2_api.http_api.id
  route_key = "GET /cities"
  target    = "integrations/${aws_apigatewayv2_integration.lambda_proxy.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.http_api.id
  name        = "$default"
  auto_deploy = true
}

# Allow API Gateway to invoke the Lambda
resource "aws_lambda_permission" "apigw_invoke" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.cities.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.http_api.execution_arn}/*/*"
}

# --- Variables & outputs ---
variable "aws_region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "ap-south-1"
}

output "api_base_url" {
  description = "Base invoke URL for the HTTP API"
  value       = aws_apigatewayv2_api.http_api.api_endpoint
}

output "cities_url" {
  description = "Full URL to fetch cities"
  value       = "${aws_apigatewayv2_api.http_api.api_endpoint}/cities"
}
