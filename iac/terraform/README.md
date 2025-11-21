# Terraform でのデプロイ

## 概要

Terraformを使用してEventBridgeインフラをコード化します。

## セットアップ

### 1. Terraformのインストール

```bash
# macOS
brew install terraform

# Ubuntu
wget -O- https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/hashicorp.list
sudo apt update && sudo apt install terraform

# バージョン確認
terraform version
```

## プロジェクト構成

```
terraform/
├── main.tf                 # メインリソース定義
├── variables.tf            # 変数定義
├── outputs.tf              # 出力定義
├── versions.tf             # プロバイダーバージョン
├── terraform.tfvars        # 変数値（gitignore推奨）
├── environments/
│   ├── dev.tfvars
│   ├── staging.tfvars
│   └── prod.tfvars
└── modules/
    ├── eventbridge/
    │   ├── main.tf
    │   ├── variables.tf
    │   └── outputs.tf
    ├── lambda/
    │   ├── main.tf
    │   ├── variables.tf
    │   └── outputs.tf
    └── storage/
        ├── main.tf
        ├── variables.tf
        └── outputs.tf
```

## メイン設定

`versions.tf`:

```hcl
terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }

  # リモートステート（S3バックエンド）
  backend "s3" {
    bucket         = "my-terraform-state"
    key            = "eventbridge-demo/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "terraform-lock"
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Environment = var.environment
      Project     = var.project_name
      ManagedBy   = "Terraform"
    }
  }
}
```

`variables.tf`:

```hcl
variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Environment name"
  type        = string
  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be dev, staging, or prod."
  }
}

variable "project_name" {
  description = "Project name for resource naming"
  type        = string
  default     = "eventbridge-demo"
}

variable "lambda_runtime" {
  description = "Lambda runtime"
  type        = string
  default     = "nodejs18.x"
}

variable "event_retention_days" {
  description = "Event retention period in days"
  type        = number
  default     = 14
}
```

`main.tf`:

```hcl
# ローカル変数
locals {
  name_prefix = "${var.project_name}-${var.environment}"
  common_tags = {
    Environment = var.environment
    Project     = var.project_name
  }
}

# カスタムイベントバス
resource "aws_cloudwatch_event_bus" "main" {
  name = "${local.name_prefix}-bus"

  tags = local.common_tags
}

# Dead Letter Queue
resource "aws_sqs_queue" "dlq" {
  name                      = "${local.name_prefix}-dlq"
  message_retention_seconds = var.event_retention_days * 86400

  tags = local.common_tags
}

# 注文処理キュー
resource "aws_sqs_queue" "orders" {
  name                       = "${local.name_prefix}-orders"
  visibility_timeout_seconds = 300
  message_retention_seconds  = var.event_retention_days * 86400

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = 3
  })

  tags = local.common_tags
}

# DynamoDB イベントストア
resource "aws_dynamodb_table" "events" {
  name           = "${local.name_prefix}-events"
  billing_mode   = "PAY_PER_REQUEST"
  hash_key       = "eventId"
  range_key      = "timestamp"
  stream_enabled = true
  stream_view_type = "NEW_AND_OLD_IMAGES"

  attribute {
    name = "eventId"
    type = "S"
  }

  attribute {
    name = "timestamp"
    type = "N"
  }

  tags = local.common_tags
}

# Lambda実行ロール
resource "aws_iam_role" "lambda_execution" {
  name = "${local.name_prefix}-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })

  tags = local.common_tags
}

# Lambda基本実行ポリシー
resource "aws_iam_role_policy_attachment" "lambda_basic" {
  role       = aws_iam_role.lambda_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# DynamoDBアクセスポリシー
resource "aws_iam_role_policy" "lambda_dynamodb" {
  name = "dynamodb-access"
  role = aws_iam_role.lambda_execution.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "dynamodb:PutItem",
          "dynamodb:GetItem",
          "dynamodb:Query"
        ]
        Resource = aws_dynamodb_table.events.arn
      }
    ]
  })
}

# Lambda関数のソースコードをzipに圧縮
data "archive_file" "lambda_zip" {
  type        = "zip"
  source_dir  = "${path.module}/lambda/order-processor"
  output_path = "${path.module}/lambda/order-processor.zip"
}

# Lambda関数
resource "aws_lambda_function" "order_processor" {
  filename         = data.archive_file.lambda_zip.output_path
  function_name    = "${local.name_prefix}-order-processor"
  role            = aws_iam_role.lambda_execution.arn
  handler         = "index.handler"
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256
  runtime         = var.lambda_runtime
  timeout         = 30

  environment {
    variables = {
      TABLE_NAME  = aws_dynamodb_table.events.name
      ENVIRONMENT = var.environment
    }
  }

  tags = local.common_tags
}

# EventBridge ルール
resource "aws_cloudwatch_event_rule" "orders" {
  name           = "${local.name_prefix}-order-rule"
  description    = "Process order events"
  event_bus_name = aws_cloudwatch_event_bus.main.name
  state          = "ENABLED"

  event_pattern = jsonencode({
    source      = ["com.myapp.orders"]
    detail-type = ["Order Placed"]
  })

  tags = local.common_tags
}

# EventBridge → Lambda ターゲット
resource "aws_cloudwatch_event_target" "lambda" {
  rule           = aws_cloudwatch_event_rule.orders.name
  event_bus_name = aws_cloudwatch_event_bus.main.name
  arn            = aws_lambda_function.order_processor.arn
  target_id      = "LambdaTarget"

  retry_policy {
    maximum_retry_attempts = 2
    maximum_event_age      = 3600
  }

  dead_letter_config {
    arn = aws_sqs_queue.dlq.arn
  }
}

# EventBridge → SQS ターゲット
resource "aws_cloudwatch_event_target" "sqs" {
  rule           = aws_cloudwatch_event_rule.orders.name
  event_bus_name = aws_cloudwatch_event_bus.main.name
  arn            = aws_sqs_queue.orders.arn
  target_id      = "SQSTarget"
}

# Lambda 権限（EventBridgeからの呼び出し）
resource "aws_lambda_permission" "eventbridge" {
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.order_processor.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.orders.arn
}

# SQS キューポリシー（EventBridgeからの送信）
resource "aws_sqs_queue_policy" "orders" {
  queue_url = aws_sqs_queue.orders.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "events.amazonaws.com"
        }
        Action   = "sqs:SendMessage"
        Resource = aws_sqs_queue.orders.arn
        Condition = {
          ArnEquals = {
            "aws:SourceArn" = aws_cloudwatch_event_rule.orders.arn
          }
        }
      }
    ]
  })
}

# 高額注文ルール
resource "aws_cloudwatch_event_rule" "high_value_orders" {
  name           = "${local.name_prefix}-high-value"
  description    = "Process high-value orders"
  event_bus_name = aws_cloudwatch_event_bus.main.name
  state          = "ENABLED"

  event_pattern = jsonencode({
    source      = ["com.myapp.orders"]
    detail-type = ["Order Placed"]
    detail = {
      total = [{
        numeric = [">=", 1000]
      }]
    }
  })

  tags = local.common_tags
}
```

`outputs.tf`:

```hcl
output "event_bus_name" {
  description = "Custom Event Bus name"
  value       = aws_cloudwatch_event_bus.main.name
}

output "event_bus_arn" {
  description = "Custom Event Bus ARN"
  value       = aws_cloudwatch_event_bus.main.arn
}

output "lambda_function_name" {
  description = "Order Processor Lambda function name"
  value       = aws_lambda_function.order_processor.function_name
}

output "lambda_function_arn" {
  description = "Order Processor Lambda function ARN"
  value       = aws_lambda_function.order_processor.arn
}

output "order_queue_url" {
  description = "Order processing queue URL"
  value       = aws_sqs_queue.orders.url
}

output "event_table_name" {
  description = "Event store DynamoDB table name"
  value       = aws_dynamodb_table.events.name
}

output "dlq_url" {
  description = "Dead Letter Queue URL"
  value       = aws_sqs_queue.dlq.url
}
```

## 環境ごとの設定

`environments/dev.tfvars`:

```hcl
environment           = "dev"
aws_region           = "us-east-1"
project_name         = "eventbridge-demo"
lambda_runtime       = "nodejs18.x"
event_retention_days = 7
```

`environments/prod.tfvars`:

```hcl
environment           = "prod"
aws_region           = "us-east-1"
project_name         = "eventbridge-demo"
lambda_runtime       = "nodejs18.x"
event_retention_days = 30
```

## デプロイ

### 1. 初期化

```bash
terraform init
```

### 2. フォーマットとバリデーション

```bash
# フォーマット
terraform fmt -recursive

# バリデーション
terraform validate
```

### 3. プラン

```bash
# 開発環境
terraform plan -var-file=environments/dev.tfvars

# 本番環境
terraform plan -var-file=environments/prod.tfvars
```

### 4. 適用

```bash
# 開発環境
terraform apply -var-file=environments/dev.tfvars

# 本番環境（承認なし）
terraform apply -var-file=environments/prod.tfvars -auto-approve
```

### 5. 破棄

```bash
terraform destroy -var-file=environments/dev.tfvars
```

## ワークスペース管理

```bash
# ワークスペースの作成
terraform workspace new dev
terraform workspace new prod

# ワークスペースの切り替え
terraform workspace select dev

# ワークスペースの一覧
terraform workspace list

# ワークスペース固有のデプロイ
terraform apply -var="environment=$(terraform workspace show)"
```

## モジュール化

`modules/eventbridge/main.tf`:

```hcl
variable "name_prefix" {
  type = string
}

variable "event_pattern" {
  type = any
}

resource "aws_cloudwatch_event_bus" "this" {
  name = "${var.name_prefix}-bus"
}

resource "aws_cloudwatch_event_rule" "this" {
  name           = "${var.name_prefix}-rule"
  event_bus_name = aws_cloudwatch_event_bus.this.name
  event_pattern  = jsonencode(var.event_pattern)
}

output "event_bus_arn" {
  value = aws_cloudwatch_event_bus.this.arn
}
```

使用例:

```hcl
module "eventbridge" {
  source = "./modules/eventbridge"

  name_prefix = local.name_prefix
  event_pattern = {
    source      = ["com.myapp.orders"]
    detail-type = ["Order Placed"]
  }
}
```

## ベストプラクティス

1. **ステート管理**
   - S3バックエンドを使用
   - DynamoDBでロックを有効化

2. **変数の管理**
   - 環境ごとに`.tfvars`ファイルを作成
   - センシティブな値は`sensitive = true`を設定

3. **モジュール化**
   - 再利用可能なモジュールを作成
   - Terraform Registryを活用

4. **バージョン管理**
   - プロバイダーのバージョンを固定
   - `terraform.lock.hcl`をコミット

## 次のステップ

- Terraform Cloudで協調作業
- Terraformモジュールの作成と公開
- Sentinelポリシーでガバナンス強化
