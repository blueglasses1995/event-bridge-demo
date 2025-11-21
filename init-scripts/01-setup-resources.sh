#!/bin/bash

echo "========================================="
echo "Initializing LocalStack resources..."
echo "========================================="

# 少し待機してLocalStackが完全に起動するのを待つ
sleep 2

# EventBridgeのイベントバスを作成
echo "Creating custom event bus..."
awslocal events create-event-bus --name custom-event-bus
awslocal events create-event-bus --name orders-event-bus
echo "✓ Created custom event buses"

# SQSキューを作成
echo "Creating SQS queues..."
awslocal sqs create-queue --queue-name eventbridge-test-queue
awslocal sqs create-queue --queue-name eventbridge-dlq
awslocal sqs create-queue --queue-name order-processing-queue
awslocal sqs create-queue --queue-name notification-queue
echo "✓ Created SQS queues"

# DynamoDBテーブルを作成
echo "Creating DynamoDB tables..."
awslocal dynamodb create-table \
  --table-name Events \
  --attribute-definitions \
    AttributeName=eventId,AttributeType=S \
    AttributeName=timestamp,AttributeType=N \
  --key-schema \
    AttributeName=eventId,KeyType=HASH \
    AttributeName=timestamp,KeyType=RANGE \
  --billing-mode PAY_PER_REQUEST

awslocal dynamodb create-table \
  --table-name Orders \
  --attribute-definitions \
    AttributeName=orderId,AttributeType=S \
  --key-schema \
    AttributeName=orderId,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST

awslocal dynamodb create-table \
  --table-name EventArchive \
  --attribute-definitions \
    AttributeName=eventType,AttributeType=S \
    AttributeName=timestamp,AttributeType=N \
  --key-schema \
    AttributeName=eventType,KeyType=HASH \
    AttributeName=timestamp,KeyType=RANGE \
  --billing-mode PAY_PER_REQUEST

echo "✓ Created DynamoDB tables"

# S3バケットを作成
echo "Creating S3 buckets..."
awslocal s3 mb s3://eventbridge-test-bucket
awslocal s3 mb s3://event-archive-bucket
awslocal s3 mb s3://lambda-deployment-bucket
echo "✓ Created S3 buckets"

# Lambda関数用のロールを作成
echo "Creating IAM roles..."
awslocal iam create-role \
  --role-name lambda-execution-role \
  --assume-role-policy-document '{
    "Version": "2012-10-17",
    "Statement": [{
      "Effect": "Allow",
      "Principal": {"Service": "lambda.amazonaws.com"},
      "Action": "sts:AssumeRole"
    }]
  }' 2>/dev/null || echo "Role already exists"

awslocal iam create-role \
  --role-name eventbridge-invoke-role \
  --assume-role-policy-document '{
    "Version": "2012-10-17",
    "Statement": [{
      "Effect": "Allow",
      "Principal": {"Service": "events.amazonaws.com"},
      "Action": "sts:AssumeRole"
    }]
  }' 2>/dev/null || echo "Role already exists"

echo "✓ Created IAM roles"

# CloudWatch Logs グループを作成
echo "Creating CloudWatch Logs groups..."
awslocal logs create-log-group --log-group-name /aws/events/rules
awslocal logs create-log-group --log-group-name /aws/lambda/event-processor
echo "✓ Created CloudWatch Logs groups"

echo "========================================="
echo "Initialization complete!"
echo "========================================="
echo ""
echo "Available resources:"
echo "  - Event Buses: default, custom-event-bus, orders-event-bus"
echo "  - SQS Queues: eventbridge-test-queue, order-processing-queue, notification-queue, eventbridge-dlq"
echo "  - DynamoDB Tables: Events, Orders, EventArchive"
echo "  - S3 Buckets: eventbridge-test-bucket, event-archive-bucket, lambda-deployment-bucket"
echo "  - IAM Roles: lambda-execution-role, eventbridge-invoke-role"
echo ""
echo "Access URLs:"
echo "  - LocalStack: http://localhost:4566"
echo "  - DynamoDB Admin: http://localhost:8001"
echo ""
