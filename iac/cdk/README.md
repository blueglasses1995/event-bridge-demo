# AWS CDK でのデプロイ

## 概要

AWS CDK (Cloud Development Kit) を使用して、TypeScriptでインフラを定義します。

## セットアップ

### 1. CDKのインストール

```bash
npm install -g aws-cdk

# バージョン確認
cdk --version
```

### 2. プロジェクトの初期化

```bash
mkdir eventbridge-cdk && cd eventbridge-cdk
cdk init app --language typescript
```

### 3. 依存パッケージのインストール

```bash
npm install @aws-cdk/aws-events @aws-cdk/aws-events-targets \
  @aws-cdk/aws-lambda @aws-cdk/aws-sqs \
  @aws-cdk/aws-dynamodb @aws-cdk/aws-s3
```

## プロジェクト構成

```
cdk/
├── bin/
│   └── eventbridge-stack.ts    # アプリケーションエントリーポイント
├── lib/
│   ├── eventbridge-stack.ts    # メインスタック
│   ├── lambda-stack.ts         # Lambda関数スタック
│   └── storage-stack.ts        # ストレージスタック
├── lambda/
│   └── order-processor/
│       └── index.ts            # Lambda関数コード
├── test/
│   └── eventbridge-stack.test.ts
├── cdk.json
├── package.json
└── tsconfig.json
```

## メインスタックの実装

`lib/eventbridge-stack.ts`:

```typescript
import * as cdk from 'aws-cdk-lib';
import * as events from 'aws-cdk-lib/aws-events';
import * as targets from 'aws-cdk-lib/aws-events-targets';
import * as lambda from 'aws-cdk-lib/aws-lambda';
import * as sqs from 'aws-cdk-lib/aws-sqs';
import * as dynamodb from 'aws-cdk-lib/aws-dynamodb';
import { Construct } from 'constructs';

export class EventBridgeStack extends cdk.Stack {
  constructor(scope: Construct, id: string, props?: cdk.StackProps) {
    super(scope, id, props);

    // 環境変数から環境名を取得
    const environment = process.env.ENVIRONMENT || 'dev';

    // カスタムイベントバス
    const eventBus = new events.EventBus(this, 'CustomEventBus', {
      eventBusName: `eventbridge-demo-${environment}`,
    });

    // Dead Letter Queue
    const dlq = new sqs.Queue(this, 'DeadLetterQueue', {
      queueName: `eventbridge-demo-${environment}-dlq`,
      retentionPeriod: cdk.Duration.days(14),
    });

    // SQSキュー
    const orderQueue = new sqs.Queue(this, 'OrderProcessingQueue', {
      queueName: `eventbridge-demo-${environment}-orders`,
      visibilityTimeout: cdk.Duration.seconds(300),
      deadLetterQueue: {
        queue: dlq,
        maxReceiveCount: 3,
      },
    });

    // DynamoDB テーブル
    const eventTable = new dynamodb.Table(this, 'EventStoreTable', {
      tableName: `eventbridge-demo-${environment}-events`,
      partitionKey: {
        name: 'eventId',
        type: dynamodb.AttributeType.STRING,
      },
      sortKey: {
        name: 'timestamp',
        type: dynamodb.AttributeType.NUMBER,
      },
      billingMode: dynamodb.BillingMode.PAY_PER_REQUEST,
      stream: dynamodb.StreamViewType.NEW_AND_OLD_IMAGES,
      removalPolicy: cdk.RemovalPolicy.DESTROY, // 開発環境のみ
    });

    // Lambda関数
    const orderProcessor = new lambda.Function(this, 'OrderProcessor', {
      functionName: `eventbridge-demo-${environment}-order-processor`,
      runtime: lambda.Runtime.NODEJS_18_X,
      handler: 'index.handler',
      code: lambda.Code.fromAsset('lambda/order-processor'),
      environment: {
        TABLE_NAME: eventTable.tableName,
        ENVIRONMENT: environment,
      },
      timeout: cdk.Duration.seconds(30),
    });

    // Lambda に DynamoDB のアクセス権限を付与
    eventTable.grantReadWriteData(orderProcessor);

    // EventBridge ルール
    const orderRule = new events.Rule(this, 'OrderEventRule', {
      ruleName: `eventbridge-demo-${environment}-order-rule`,
      description: 'Process order events',
      eventBus: eventBus,
      eventPattern: {
        source: ['com.myapp.orders'],
        detailType: ['Order Placed'],
      },
    });

    // ルールにターゲットを追加
    orderRule.addTarget(
      new targets.LambdaFunction(orderProcessor, {
        retryAttempts: 2,
        maxEventAge: cdk.Duration.hours(1),
        deadLetterQueue: dlq,
      })
    );

    orderRule.addTarget(new targets.SqsQueue(orderQueue));

    // 高額注文用のルール
    const highValueOrderRule = new events.Rule(this, 'HighValueOrderRule', {
      ruleName: `eventbridge-demo-${environment}-high-value`,
      description: 'Process high-value orders',
      eventBus: eventBus,
      eventPattern: {
        source: ['com.myapp.orders'],
        detailType: ['Order Placed'],
        detail: {
          total: [{ numeric: ['>=', 1000] }],
        },
      },
    });

    // 高額注文は優先的に処理
    const highValueQueue = new sqs.Queue(this, 'HighValueQueue', {
      queueName: `eventbridge-demo-${environment}-high-value`,
      visibilityTimeout: cdk.Duration.seconds(300),
    });

    highValueOrderRule.addTarget(new targets.SqsQueue(highValueQueue));

    // スタック出力
    new cdk.CfnOutput(this, 'EventBusName', {
      value: eventBus.eventBusName,
      description: 'Custom Event Bus Name',
      exportName: `${this.stackName}-EventBusName`,
    });

    new cdk.CfnOutput(this, 'EventBusArn', {
      value: eventBus.eventBusArn,
      description: 'Custom Event Bus ARN',
    });

    new cdk.CfnOutput(this, 'OrderProcessorArn', {
      value: orderProcessor.functionArn,
      description: 'Order Processor Lambda Function ARN',
    });

    new cdk.CfnOutput(this, 'OrderQueueUrl', {
      value: orderQueue.queueUrl,
      description: 'Order Processing Queue URL',
    });

    new cdk.CfnOutput(this, 'EventTableName', {
      value: eventTable.tableName,
      description: 'Event Store Table Name',
    });

    // タグの追加
    cdk.Tags.of(this).add('Environment', environment);
    cdk.Tags.of(this).add('Project', 'eventbridge-demo');
  }
}
```

## Lambda関数の実装

`lambda/order-processor/index.ts`:

```typescript
import { EventBridgeEvent, Context } from 'aws-lambda';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, PutCommand } from '@aws-sdk/lib-dynamodb';

const client = new DynamoDBClient({});
const docClient = DynamoDBDocumentClient.from(client);

interface OrderDetail {
  orderId: string;
  customerId: string;
  total: number;
  items: any[];
}

export const handler = async (
  event: EventBridgeEvent<'Order Placed', OrderDetail>,
  context: Context
) => {
  console.log('Event:', JSON.stringify(event, null, 2));

  try {
    // DynamoDBに保存
    const command = new PutCommand({
      TableName: process.env.TABLE_NAME!,
      Item: {
        eventId: event.id,
        timestamp: new Date(event.time).getTime(),
        eventType: event['detail-type'],
        source: event.source,
        detail: event.detail,
        processedAt: Date.now(),
        requestId: context.requestId,
      },
    });

    await docClient.send(command);
    console.log('✓ Event stored in DynamoDB');

    return {
      statusCode: 200,
      body: JSON.stringify({
        message: 'Order processed successfully',
        orderId: event.detail.orderId,
      }),
    };
  } catch (error) {
    console.error('Failed to process order:', error);
    throw error;
  }
};
```

`lambda/order-processor/package.json`:

```json
{
  "name": "order-processor",
  "version": "1.0.0",
  "dependencies": {
    "@aws-sdk/client-dynamodb": "^3.450.0",
    "@aws-sdk/lib-dynamodb": "^3.450.0",
    "@types/aws-lambda": "^8.10.126"
  }
}
```

## アプリケーションエントリーポイント

`bin/eventbridge-stack.ts`:

```typescript
#!/usr/bin/env node
import 'source-map-support/register';
import * as cdk from 'aws-cdk-lib';
import { EventBridgeStack } from '../lib/eventbridge-stack';

const app = new cdk.App();

const environment = app.node.tryGetContext('environment') || 'dev';

new EventBridgeStack(app, `EventBridgeStack-${environment}`, {
  env: {
    account: process.env.CDK_DEFAULT_ACCOUNT,
    region: process.env.CDK_DEFAULT_REGION,
  },
  stackName: `eventbridge-demo-${environment}`,
});

app.synth();
```

## デプロイ

### 1. Bootstrap (初回のみ)

```bash
cdk bootstrap
```

### 2. Synthsize

```bash
# CloudFormationテンプレートを生成
cdk synth

# 特定の環境用
cdk synth -c environment=prod
```

### 3. Diff確認

```bash
cdk diff
```

### 4. デプロイ

```bash
# 開発環境
ENVIRONMENT=dev cdk deploy

# 本番環境
ENVIRONMENT=prod cdk deploy -c environment=prod

# すべてのスタック
cdk deploy --all

# 承認なしでデプロイ
cdk deploy --require-approval never
```

### 5. 削除

```bash
cdk destroy

# 特定の環境
cdk destroy -c environment=dev
```

## テスト

`test/eventbridge-stack.test.ts`:

```typescript
import * as cdk from 'aws-cdk-lib';
import { Template } from 'aws-cdk-lib/assertions';
import { EventBridgeStack } from '../lib/eventbridge-stack';

describe('EventBridge Stack', () => {
  test('Event Bus Created', () => {
    const app = new cdk.App();
    const stack = new EventBridgeStack(app, 'TestStack');
    const template = Template.fromStack(stack);

    template.hasResourceProperties('AWS::Events::EventBus', {
      Name: 'eventbridge-demo-dev',
    });
  });

  test('Lambda Function Created', () => {
    const app = new cdk.App();
    const stack = new EventBridgeStack(app, 'TestStack');
    const template = Template.fromStack(stack);

    template.hasResourceProperties('AWS::Lambda::Function', {
      Runtime: 'nodejs18.x',
      Handler: 'index.handler',
    });
  });

  test('Event Rule Created', () => {
    const app = new cdk.App();
    const stack = new EventBridgeStack(app, 'TestStack');
    const template = Template.fromStack(stack);

    template.hasResourceProperties('AWS::Events::Rule', {
      EventPattern: {
        source: ['com.myapp.orders'],
        'detail-type': ['Order Placed'],
      },
    });
  });
});
```

テストの実行:

```bash
npm test
```

## CI/CD統合

`.github/workflows/cdk-deploy.yml`:

```yaml
name: CDK Deploy

on:
  push:
    branches:
      - main
      - develop

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v3

      - name: Setup Node.js
        uses: actions/setup-node@v3
        with:
          node-version: '18'

      - name: Install dependencies
        run: npm ci

      - name: Run tests
        run: npm test

      - name: Configure AWS credentials
        uses: aws-actions/configure-aws-credentials@v2
        with:
          aws-access-key-id: ${{ secrets.AWS_ACCESS_KEY_ID }}
          aws-secret-access-key: ${{ secrets.AWS_SECRET_ACCESS_KEY }}
          aws-region: us-east-1

      - name: CDK Deploy
        run: |
          npm run cdk -- deploy --require-approval never
        env:
          ENVIRONMENT: ${{ github.ref == 'refs/heads/main' && 'prod' || 'dev' }}
```

## ベストプラクティス

1. **コンストラクトの再利用**
   ```typescript
   // カスタムコンストラクト
   export class EventProcessorConstruct extends Construct {
     constructor(scope: Construct, id: string, props: EventProcessorProps) {
       super(scope, id);
       // リソースの定義
     }
   }
   ```

2. **環境ごとの設定**
   ```typescript
   const config = {
     dev: { retentionDays: 7 },
     prod: { retentionDays: 30 },
   };
   ```

3. **タイプセーフティ**
   - TypeScriptの型システムを活用
   - コンパイル時にエラーを検出

## 次のステップ

- [Terraform](../terraform/README.md) での実装を比較
- CDK Pipelinesで自動デプロイを構築
