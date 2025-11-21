# ハンズオン 02: Lambda統合

## 学習目標

- EventBridgeからLambda関数を呼び出す方法を学ぶ
- Lambda関数でイベントを処理する
- エラーハンドリングとリトライ戦略
- Dead Letter Queue (DLQ) の設定

## セットアップ

```bash
cd hands-on/02-lambda-integration
npm install
```

## ハンズオン内容

### 1. Lambda関数の作成とデプロイ

#### 1.1 シンプルなイベントプロセッサ

`functions/order-processor/index.ts`:

```typescript
import { EventBridgeEvent, Context } from 'aws-lambda';

interface OrderDetail {
  orderId: string;
  customerId: string;
  total: number;
  items: Array<{
    sku: string;
    quantity: number;
    price: number;
  }>;
  timestamp: string;
}

export const handler = async (
  event: EventBridgeEvent<'Order Placed', OrderDetail>,
  context: Context
) => {
  console.log('Received event:', JSON.stringify(event, null, 2));
  console.log('Request ID:', context.requestId);

  const { orderId, customerId, total, items } = event.detail;

  try {
    // 注文処理のロジック
    console.log(`Processing order ${orderId} for customer ${customerId}`);
    console.log(`Total amount: $${total}`);
    console.log(`Number of items: ${items.length}`);

    // ビジネスロジックをここに実装
    // 例: データベースへの保存、在庫確認、決済処理など
    await processOrder(event.detail);

    console.log(`✓ Order ${orderId} processed successfully`);

    return {
      statusCode: 200,
      body: JSON.stringify({
        message: 'Order processed successfully',
        orderId,
      }),
    };
  } catch (error) {
    console.error(`✗ Failed to process order ${orderId}:`, error);

    // エラーを投げることで、EventBridgeがリトライする
    throw error;
  }
};

async function processOrder(order: OrderDetail): Promise<void> {
  // 実際の処理をシミュレート
  await new Promise((resolve) => setTimeout(resolve, 100));

  // ビジネスルールの検証
  if (order.total < 0) {
    throw new Error('Invalid order total');
  }

  if (order.items.length === 0) {
    throw new Error('Order must contain at least one item');
  }

  // 正常処理
  console.log('Order validation passed');
}
```

#### 1.2 Lambda関数のパッケージング

`functions/order-processor/package.json`:

```json
{
  "name": "order-processor",
  "version": "1.0.0",
  "main": "index.js",
  "dependencies": {
    "@types/aws-lambda": "^8.10.126"
  },
  "devDependencies": {
    "@types/node": "^20.9.0",
    "typescript": "^5.2.2"
  },
  "scripts": {
    "build": "tsc",
    "package": "npm run build && zip -r function.zip dist node_modules package.json"
  }
}
```

`functions/order-processor/tsconfig.json`:

```json
{
  "compilerOptions": {
    "target": "ES2020",
    "module": "commonjs",
    "outDir": "./dist",
    "rootDir": "./",
    "strict": true,
    "esModuleInterop": true,
    "skipLibCheck": true,
    "forceConsistentCasingInFileNames": true
  },
  "include": ["*.ts"],
  "exclude": ["node_modules", "dist"]
}
```

#### 1.3 LocalStackへのデプロイ

`scripts/deploy-lambda.ts`:

```typescript
import {
  CreateFunctionCommand,
  UpdateFunctionCodeCommand,
  GetFunctionCommand,
} from '@aws-sdk/client-lambda';
import { lambdaClient } from '../../src/utils/aws-clients';
import * as fs from 'fs';
import * as path from 'path';

async function deployLambda(functionName: string, zipPath: string) {
  const zipBuffer = fs.readFileSync(zipPath);

  try {
    // 既存の関数を確認
    const getCommand = new GetFunctionCommand({ FunctionName: functionName });
    await lambdaClient.send(getCommand);

    // 存在する場合は更新
    console.log(`Updating existing function: ${functionName}`);
    const updateCommand = new UpdateFunctionCodeCommand({
      FunctionName: functionName,
      ZipFile: zipBuffer,
    });
    await lambdaClient.send(updateCommand);
    console.log('✓ Function updated');
  } catch (error: any) {
    if (error.name === 'ResourceNotFoundException') {
      // 存在しない場合は新規作成
      console.log(`Creating new function: ${functionName}`);
      const createCommand = new CreateFunctionCommand({
        FunctionName: functionName,
        Runtime: 'nodejs18.x',
        Role: 'arn:aws:iam::000000000000:role/lambda-execution-role',
        Handler: 'dist/index.handler',
        Code: {
          ZipFile: zipBuffer,
        },
        Environment: {
          Variables: {
            NODE_ENV: 'development',
          },
        },
        Timeout: 30,
        MemorySize: 256,
      });
      await lambdaClient.send(createCommand);
      console.log('✓ Function created');
    } else {
      throw error;
    }
  }
}

async function main() {
  const functionName = 'order-processor';
  const zipPath = path.join(
    __dirname,
    '../functions/order-processor/function.zip'
  );

  if (!fs.existsSync(zipPath)) {
    console.error('Function package not found. Please run: npm run build:lambda');
    process.exit(1);
  }

  await deployLambda(functionName, zipPath);
  console.log(`\nFunction deployed: ${functionName}`);
  console.log('ARN: arn:aws:lambda:us-east-1:000000000000:function:order-processor');
}

main();
```

### 2. EventBridgeルールの作成

#### 2.1 Lambda関数をターゲットに設定

`examples/01-setup-lambda-rule.ts`:

```typescript
import {
  PutRuleCommand,
  PutTargetsCommand,
  ListTargetsByRuleCommand,
} from '@aws-sdk/client-eventbridge';
import { eventBridgeClient } from '../../src/utils/aws-clients';

async function setupLambdaRule() {
  const ruleName = 'process-orders-with-lambda';
  const functionArn =
    'arn:aws:lambda:us-east-1:000000000000:function:order-processor';

  // ルールの作成
  console.log('Creating rule...');
  const ruleCommand = new PutRuleCommand({
    Name: ruleName,
    Description: 'Send order events to Lambda function',
    State: 'ENABLED',
    EventPattern: JSON.stringify({
      source: ['com.myapp.orders'],
      'detail-type': ['Order Placed'],
    }),
  });

  const ruleResponse = await eventBridgeClient.send(ruleCommand);
  console.log('✓ Rule created:', ruleResponse.RuleArn);

  // Lambda関数をターゲットに追加
  console.log('\nAdding Lambda target...');
  const targetCommand = new PutTargetsCommand({
    Rule: ruleName,
    Targets: [
      {
        Id: '1',
        Arn: functionArn,
        RetryPolicy: {
          MaximumRetryAttempts: 2,
          MaximumEventAge: 3600, // 1時間
        },
        DeadLetterConfig: {
          Arn: 'arn:aws:sqs:us-east-1:000000000000:eventbridge-dlq',
        },
      },
    ],
  });

  await eventBridgeClient.send(targetCommand);
  console.log('✓ Lambda target added');

  // ターゲットの確認
  console.log('\nVerifying targets...');
  const listTargetsCommand = new ListTargetsByRuleCommand({
    Rule: ruleName,
  });
  const targetsResponse = await eventBridgeClient.send(listTargetsCommand);

  console.log('Configured targets:');
  targetsResponse.Targets?.forEach((target) => {
    console.log(`  - ID: ${target.Id}`);
    console.log(`    ARN: ${target.Arn}`);
    console.log(`    Retry Attempts: ${target.RetryPolicy?.MaximumRetryAttempts}`);
    console.log(`    DLQ: ${target.DeadLetterConfig?.Arn}`);
  });
}

setupLambdaRule();
```

**実行:**

```bash
# Lambda関数のビルドとデプロイ
cd functions/order-processor
npm install
npm run build
npm run package
cd ../..

# Lambda関数をLocalStackにデプロイ
npx ts-node scripts/deploy-lambda.ts

# ルールの作成
npx ts-node examples/01-setup-lambda-rule.ts
```

### 3. イベントの送信とテスト

#### 3.1 テストイベントの送信

`examples/02-send-test-events.ts`:

```typescript
import { PutEventsCommand } from '@aws-sdk/client-eventbridge';
import { eventBridgeClient } from '../../src/utils/aws-clients';

async function sendTestEvents() {
  const events = [
    // 正常なイベント
    {
      Source: 'com.myapp.orders',
      DetailType: 'Order Placed',
      Detail: JSON.stringify({
        orderId: 'ORD-001',
        customerId: 'CUST-123',
        total: 99.99,
        items: [
          { sku: 'ITEM-001', quantity: 2, price: 49.99 },
        ],
        timestamp: new Date().toISOString(),
      }),
    },
    // 高額注文
    {
      Source: 'com.myapp.orders',
      DetailType: 'Order Placed',
      Detail: JSON.stringify({
        orderId: 'ORD-002',
        customerId: 'CUST-456',
        total: 1599.99,
        items: [
          { sku: 'ITEM-002', quantity: 1, price: 1599.99 },
        ],
        timestamp: new Date().toISOString(),
      }),
    },
    // 無効な注文（エラーテスト用）
    {
      Source: 'com.myapp.orders',
      DetailType: 'Order Placed',
      Detail: JSON.stringify({
        orderId: 'ORD-003',
        customerId: 'CUST-789',
        total: -50, // 無効な金額
        items: [],  // 空のアイテムリスト
        timestamp: new Date().toISOString(),
      }),
    },
  ];

  console.log(`Sending ${events.length} test events...\n`);

  const command = new PutEventsCommand({ Entries: events });
  const response = await eventBridgeClient.send(command);

  console.log('✓ Events sent');
  console.log(`Failed: ${response.FailedEntryCount || 0}`);
  console.log(`Successful: ${events.length - (response.FailedEntryCount || 0)}`);

  console.log('\nWait a few seconds and check:');
  console.log('1. Lambda logs: docker-compose logs localstack | grep order-processor');
  console.log('2. DLQ messages: npx ts-node examples/03-check-dlq.ts');
}

sendTestEvents();
```

#### 3.2 DLQのチェック

`examples/03-check-dlq.ts`:

```typescript
import {
  ReceiveMessageCommand,
  GetQueueUrlCommand,
} from '@aws-sdk/client-sqs';
import { sqsClient } from '../../src/utils/aws-clients';

async function checkDLQ() {
  // DLQ URLの取得
  const queueUrlCommand = new GetQueueUrlCommand({
    QueueName: 'eventbridge-dlq',
  });
  const queueUrlResponse = await sqsClient.send(queueUrlCommand);
  const queueUrl = queueUrlResponse.QueueUrl!;

  console.log('Checking Dead Letter Queue...\n');

  const receiveCommand = new ReceiveMessageCommand({
    QueueUrl: queueUrl,
    MaxNumberOfMessages: 10,
    WaitTimeSeconds: 2,
  });

  const response = await sqsClient.send(receiveCommand);

  if (!response.Messages || response.Messages.length === 0) {
    console.log('✓ No failed events in DLQ');
    return;
  }

  console.log(`Found ${response.Messages.length} failed events:\n`);

  response.Messages.forEach((message, index) => {
    const body = JSON.parse(message.Body!);
    console.log(`Failed Event ${index + 1}:`);
    console.log('  Source:', body.source);
    console.log('  Detail Type:', body['detail-type']);
    console.log('  Detail:', JSON.stringify(body.detail, null, 2));
    console.log('  Error Info:', message.Attributes);
    console.log('---\n');
  });
}

checkDLQ();
```

### 4. 高度なパターン

#### 4.1 入力変換を使用したLambda呼び出し

`examples/04-input-transformation.ts`:

```typescript
import {
  PutRuleCommand,
  PutTargetsCommand,
} from '@aws-sdk/client-eventbridge';
import { eventBridgeClient } from '../../src/utils/aws-clients';

async function setupWithInputTransformation() {
  const ruleName = 'orders-with-transformation';

  // ルールの作成
  const ruleCommand = new PutRuleCommand({
    Name: ruleName,
    EventPattern: JSON.stringify({
      source: ['com.myapp.orders'],
      'detail-type': ['Order Placed'],
    }),
  });
  await eventBridgeClient.send(ruleCommand);

  // 入力変換を使用したターゲット設定
  const targetCommand = new PutTargetsCommand({
    Rule: ruleName,
    Targets: [
      {
        Id: '1',
        Arn: 'arn:aws:lambda:us-east-1:000000000000:function:order-processor',
        InputTransformer: {
          InputPathsMap: {
            orderId: '$.detail.orderId',
            total: '$.detail.total',
            timestamp: '$.time',
          },
          InputTemplate: JSON.stringify({
            message: 'Processing order <orderId>',
            orderTotal: '<total>',
            receivedAt: '<timestamp>',
            priority: 'normal',
          }),
        },
      },
    ],
  });

  await eventBridgeClient.send(targetCommand);
  console.log('✓ Rule with input transformation created');
}

setupWithInputTransformation();
```

#### 4.2 複数のLambda関数へのファンアウト

`examples/05-fanout-pattern.ts`:

```typescript
import {
  PutRuleCommand,
  PutTargetsCommand,
} from '@aws-sdk/client-eventbridge';
import { eventBridgeClient } from '../../src/utils/aws-clients';

async function setupFanout() {
  const ruleName = 'order-fanout';

  // ルールの作成
  const ruleCommand = new PutRuleCommand({
    Name: ruleName,
    EventPattern: JSON.stringify({
      source: ['com.myapp.orders'],
      'detail-type': ['Order Placed'],
    }),
  });
  await eventBridgeClient.send(ruleCommand);

  // 複数のLambda関数をターゲットに設定
  const targetCommand = new PutTargetsCommand({
    Rule: ruleName,
    Targets: [
      {
        Id: '1',
        Arn: 'arn:aws:lambda:us-east-1:000000000000:function:order-processor',
      },
      {
        Id: '2',
        Arn: 'arn:aws:lambda:us-east-1:000000000000:function:inventory-updater',
      },
      {
        Id: '3',
        Arn: 'arn:aws:lambda:us-east-1:000000000000:function:notification-sender',
      },
      {
        Id: '4',
        Arn: 'arn:aws:lambda:us-east-1:000000000000:function:analytics-tracker',
      },
    ],
  });

  await eventBridgeClient.send(targetCommand);
  console.log('✓ Fanout pattern configured');
  console.log('One event will trigger 4 Lambda functions in parallel');
}

setupFanout();
```

### 5. エラーハンドリングのベストプラクティス

#### 5.1 冪等性の実装

`functions/idempotent-processor/index.ts`:

```typescript
import { EventBridgeEvent } from 'aws-lambda';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, PutCommand, GetCommand } from '@aws-sdk/lib-dynamodb';

const client = new DynamoDBClient({
  endpoint: process.env.AWS_ENDPOINT_URL,
  region: 'us-east-1',
});
const docClient = DynamoDBDocumentClient.from(client);

export const handler = async (event: EventBridgeEvent<string, any>) => {
  const eventId = event.id;
  const tableName = 'EventArchive';

  // 処理済みかチェック
  const getCommand = new GetCommand({
    TableName: tableName,
    Key: {
      eventType: event['detail-type'],
      timestamp: new Date(event.time).getTime(),
    },
  });

  const existing = await docClient.send(getCommand);

  if (existing.Item) {
    console.log(`Event ${eventId} already processed, skipping...`);
    return {
      statusCode: 200,
      body: 'Already processed',
    };
  }

  try {
    // ビジネスロジックの実行
    await processEvent(event);

    // 処理完了を記録
    const putCommand = new PutCommand({
      TableName: tableName,
      Item: {
        eventType: event['detail-type'],
        timestamp: new Date(event.time).getTime(),
        eventId,
        processedAt: Date.now(),
        detail: event.detail,
      },
    });

    await docClient.send(putCommand);
    console.log(`✓ Event ${eventId} processed and recorded`);

    return {
      statusCode: 200,
      body: 'Processed successfully',
    };
  } catch (error) {
    console.error('Processing failed:', error);
    throw error;
  }
};

async function processEvent(event: EventBridgeEvent<string, any>): Promise<void> {
  // 実際のビジネスロジック
  console.log('Processing event:', event.id);
  await new Promise((resolve) => setTimeout(resolve, 100));
}
```

## 演習問題

### 演習1: 条件付き処理

Lambda関数内で、注文金額に応じて異なる処理を実装してください:
- $100未満: 標準処理
- $100-$1000: 優先処理
- $1000以上: VIP処理とマネージャーへの通知

### 演習2: エラーハンドリング

特定のエラー（例: 一時的なネットワークエラー）の場合のみリトライし、ビジネスロジックエラーの場合はDLQに送信する仕組みを実装してください。

### 演習3: メトリクスとログ

Lambda関数内でカスタムメトリクスを記録し、CloudWatch Logsに構造化ログを出力してください。

## まとめ

このハンズオンで学んだこと:

- ✓ Lambda関数の作成とデプロイ
- ✓ EventBridgeからLambdaの呼び出し
- ✓ リトライポリシーとDLQの設定
- ✓ 入力変換とファンアウトパターン
- ✓ 冪等性の実装

## 次のステップ

次は [SQS統合](../03-sqs-integration/README.md) に進んでください。
