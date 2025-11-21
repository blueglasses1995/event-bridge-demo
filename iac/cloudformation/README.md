# CloudFormation でのデプロイ

## 概要

AWS CloudFormationを使用してEventBridgeインフラをデプロイします。

## ファイル構成

```
cloudformation/
├── README.md
├── eventbridge-stack.yaml       # メインスタック
├── parameters/
│   ├── dev.json                 # 開発環境パラメータ
│   ├── staging.json             # ステージング環境パラメータ
│   └── prod.json                # 本番環境パラメータ
└── nested-stacks/
    ├── event-bus.yaml           # イベントバススタック
    ├── lambda.yaml              # Lambda関数スタック
    └── storage.yaml             # ストレージスタック
```

## デプロイ方法

### 1. パラメータの準備

`parameters/dev.json`:

```json
[
  {
    "ParameterKey": "Environment",
    "ParameterValue": "dev"
  },
  {
    "ParameterKey": "ProjectName",
    "ParameterValue": "eventbridge-demo"
  }
]
```

### 2. デプロイ実行

```bash
# バリデーション
aws cloudformation validate-template \
  --template-body file://eventbridge-stack.yaml

# デプロイ
aws cloudformation deploy \
  --template-file eventbridge-stack.yaml \
  --stack-name eventbridge-demo-dev \
  --parameter-overrides file://parameters/dev.json \
  --capabilities CAPABILITY_IAM \
  --tags Environment=dev Project=eventbridge-demo

# スタックの確認
aws cloudformation describe-stacks \
  --stack-name eventbridge-demo-dev
```

### 3. 出力の取得

```bash
aws cloudformation describe-stacks \
  --stack-name eventbridge-demo-dev \
  --query 'Stacks[0].Outputs'
```

## メインテンプレート

`eventbridge-stack.yaml`:

```yaml
AWSTemplateFormatVersion: '2010-09-09'
Description: 'EventBridge Demo Stack'

Parameters:
  Environment:
    Type: String
    Default: dev
    AllowedValues:
      - dev
      - staging
      - prod
    Description: Environment name

  ProjectName:
    Type: String
    Default: eventbridge-demo
    Description: Project name for resource naming

Resources:
  # カスタムイベントバス
  CustomEventBus:
    Type: AWS::Events::EventBus
    Properties:
      Name: !Sub '${ProjectName}-${Environment}-bus'
      Tags:
        - Key: Environment
          Value: !Ref Environment
        - Key: Project
          Value: !Ref ProjectName

  # SQSキュー
  OrderProcessingQueue:
    Type: AWS::SQS::Queue
    Properties:
      QueueName: !Sub '${ProjectName}-${Environment}-order-queue'
      VisibilityTimeout: 300
      MessageRetentionPeriod: 1209600  # 14 days
      RedrivePolicy:
        deadLetterTargetArn: !GetAtt DeadLetterQueue.Arn
        maxReceiveCount: 3
      Tags:
        - Key: Environment
          Value: !Ref Environment

  # Dead Letter Queue
  DeadLetterQueue:
    Type: AWS::SQS::Queue
    Properties:
      QueueName: !Sub '${ProjectName}-${Environment}-dlq'
      MessageRetentionPeriod: 1209600

  # DynamoDB イベントストア
  EventStoreTable:
    Type: AWS::DynamoDB::Table
    Properties:
      TableName: !Sub '${ProjectName}-${Environment}-events'
      BillingMode: PAY_PER_REQUEST
      AttributeDefinitions:
        - AttributeName: eventId
          AttributeType: S
        - AttributeName: timestamp
          AttributeType: N
      KeySchema:
        - AttributeName: eventId
          KeyType: HASH
        - AttributeName: timestamp
          KeyType: RANGE
      StreamSpecification:
        StreamViewType: NEW_AND_OLD_IMAGES
      Tags:
        - Key: Environment
          Value: !Ref Environment

  # Lambda実行ロール
  LambdaExecutionRole:
    Type: AWS::IAM::Role
    Properties:
      RoleName: !Sub '${ProjectName}-${Environment}-lambda-role'
      AssumeRolePolicyDocument:
        Version: '2012-10-17'
        Statement:
          - Effect: Allow
            Principal:
              Service: lambda.amazonaws.com
            Action: 'sts:AssumeRole'
      ManagedPolicyArns:
        - 'arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole'
      Policies:
        - PolicyName: DynamoDBAccess
          PolicyDocument:
            Version: '2012-10-17'
            Statement:
              - Effect: Allow
                Action:
                  - 'dynamodb:PutItem'
                  - 'dynamodb:GetItem'
                  - 'dynamodb:Query'
                Resource: !GetAtt EventStoreTable.Arn

  # Lambda関数
  OrderProcessorFunction:
    Type: AWS::Lambda::Function
    Properties:
      FunctionName: !Sub '${ProjectName}-${Environment}-order-processor'
      Runtime: nodejs18.x
      Handler: index.handler
      Role: !GetAtt LambdaExecutionRole.Arn
      Code:
        ZipFile: |
          exports.handler = async (event) => {
            console.log('Event received:', JSON.stringify(event, null, 2));
            return {
              statusCode: 200,
              body: 'Event processed'
            };
          };
      Environment:
        Variables:
          TABLE_NAME: !Ref EventStoreTable
          ENVIRONMENT: !Ref Environment
      Tags:
        - Key: Environment
          Value: !Ref Environment

  # EventBridge ルール
  OrderEventRule:
    Type: AWS::Events::Rule
    Properties:
      Name: !Sub '${ProjectName}-${Environment}-order-rule'
      Description: 'Process order events'
      EventBusName: !Ref CustomEventBus
      State: ENABLED
      EventPattern:
        source:
          - com.myapp.orders
        detail-type:
          - Order Placed
      Targets:
        - Arn: !GetAtt OrderProcessorFunction.Arn
          Id: LambdaTarget
          RetryPolicy:
            MaximumRetryAttempts: 2
            MaximumEventAgeInSeconds: 3600
          DeadLetterConfig:
            Arn: !GetAtt DeadLetterQueue.Arn
        - Arn: !GetAtt OrderProcessingQueue.Arn
          Id: SQSTarget

  # Lambda権限（EventBridgeからの呼び出し）
  LambdaInvokePermission:
    Type: AWS::Lambda::Permission
    Properties:
      FunctionName: !Ref OrderProcessorFunction
      Action: 'lambda:InvokeFunction'
      Principal: events.amazonaws.com
      SourceArn: !GetAtt OrderEventRule.Arn

  # EventBridge → SQS 権限
  EventBridgeToSQSPolicy:
    Type: AWS::SQS::QueuePolicy
    Properties:
      Queues:
        - !Ref OrderProcessingQueue
      PolicyDocument:
        Statement:
          - Effect: Allow
            Principal:
              Service: events.amazonaws.com
            Action: 'sqs:SendMessage'
            Resource: !GetAtt OrderProcessingQueue.Arn
            Condition:
              ArnEquals:
                'aws:SourceArn': !GetAtt OrderEventRule.Arn

Outputs:
  EventBusArn:
    Description: Custom Event Bus ARN
    Value: !GetAtt CustomEventBus.Arn
    Export:
      Name: !Sub '${AWS::StackName}-EventBusArn'

  EventBusName:
    Description: Custom Event Bus Name
    Value: !Ref CustomEventBus
    Export:
      Name: !Sub '${AWS::StackName}-EventBusName'

  OrderProcessorFunctionArn:
    Description: Order Processor Lambda Function ARN
    Value: !GetAtt OrderProcessorFunction.Arn

  OrderQueueUrl:
    Description: Order Processing Queue URL
    Value: !Ref OrderProcessingQueue

  EventStoreTableName:
    Description: Event Store DynamoDB Table Name
    Value: !Ref EventStoreTable
```

## スタックの更新

```bash
aws cloudformation update-stack \
  --stack-name eventbridge-demo-dev \
  --template-body file://eventbridge-stack.yaml \
  --parameter-overrides file://parameters/dev.json \
  --capabilities CAPABILITY_IAM
```

## スタックの削除

```bash
aws cloudformation delete-stack \
  --stack-name eventbridge-demo-dev

# 削除の確認
aws cloudformation wait stack-delete-complete \
  --stack-name eventbridge-demo-dev
```

## トラブルシューティング

### スタックが失敗した場合

```bash
# スタックイベントの確認
aws cloudformation describe-stack-events \
  --stack-name eventbridge-demo-dev \
  --max-items 20

# エラーの詳細確認
aws cloudformation describe-stack-events \
  --stack-name eventbridge-demo-dev \
  --query 'StackEvents[?ResourceStatus==`CREATE_FAILED`]'
```

### ロールバック

```bash
# スタックのロールバック
aws cloudformation continue-update-rollback \
  --stack-name eventbridge-demo-dev
```

## ベストプラクティス

1. **パラメータの使用**
   - 環境ごとに異なる値はパラメータ化
   - デフォルト値を適切に設定

2. **タグの活用**
   - すべてのリソースにタグを付与
   - コスト追跡を容易にする

3. **出力の定義**
   - 他のスタックで使用する値を出力
   - Export機能で共有

4. **変更セットの使用**
   ```bash
   aws cloudformation create-change-set \
     --stack-name eventbridge-demo-dev \
     --change-set-name update-lambda \
     --template-body file://eventbridge-stack.yaml

   aws cloudformation describe-change-set \
     --change-set-name update-lambda \
     --stack-name eventbridge-demo-dev

   aws cloudformation execute-change-set \
     --change-set-name update-lambda \
     --stack-name eventbridge-demo-dev
   ```

## 次のステップ

- [AWS CDK](../cdk/README.md) での実装を比較
- [Terraform](../terraform/README.md) での実装を比較
