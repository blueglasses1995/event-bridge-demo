# ハンズオン 01: EventBridgeの基本的な使い方

## 学習目標

- EventBridgeにイベントを送信する方法を学ぶ
- イベントバスの作成と管理
- ルールの作成とイベントパターンマッチング
- イベントの受信と処理

## 前提条件

- [ローカル開発環境](../../docs/setup/local-development.md)のセットアップが完了していること
- LocalStackが起動していること

## セットアップ

```bash
# LocalStackの起動
npm run localstack:start

# 依存パッケージのインストール
npm install

# 環境変数の設定
cp .env.example .env
```

## ハンズオン内容

### 1. イベントの送信

#### 1.1 最もシンプルなイベント送信

`examples/01-simple-event.ts`:

```typescript
import { PutEventsCommand } from '@aws-sdk/client-eventbridge';
import { eventBridgeClient } from '../../src/utils/aws-clients';

async function sendSimpleEvent() {
  const command = new PutEventsCommand({
    Entries: [
      {
        Source: 'com.myapp.demo',
        DetailType: 'User Signup',
        Detail: JSON.stringify({
          userId: 'user-123',
          email: 'user@example.com',
          timestamp: new Date().toISOString(),
        }),
      },
    ],
  });

  try {
    const response = await eventBridgeClient.send(command);
    console.log('✓ Event sent successfully');
    console.log('Response:', JSON.stringify(response, null, 2));

    if (response.FailedEntryCount && response.FailedEntryCount > 0) {
      console.error('Failed entries:', response.Entries);
    }
  } catch (error) {
    console.error('✗ Failed to send event:', error);
  }
}

sendSimpleEvent();
```

**実行:**

```bash
npx ts-node hands-on/01-basic-usage/examples/01-simple-event.ts
```

**解説:**

- `Source`: イベントの発生元を識別する文字列（逆ドメイン記法を推奨）
- `DetailType`: イベントの種類を説明する文字列
- `Detail`: イベントの詳細情報（JSON文字列）

#### 1.2 複数のイベントをバッチ送信

`examples/02-batch-events.ts`:

```typescript
import { PutEventsCommand } from '@aws-sdk/client-eventbridge';
import { eventBridgeClient } from '../../src/utils/aws-clients';

async function sendBatchEvents() {
  const events = [
    {
      Source: 'com.myapp.orders',
      DetailType: 'Order Placed',
      Detail: JSON.stringify({
        orderId: 'ORD-001',
        total: 99.99,
        items: [{ sku: 'ITEM-001', quantity: 2 }],
      }),
    },
    {
      Source: 'com.myapp.orders',
      DetailType: 'Order Placed',
      Detail: JSON.stringify({
        orderId: 'ORD-002',
        total: 149.99,
        items: [{ sku: 'ITEM-002', quantity: 1 }],
      }),
    },
    {
      Source: 'com.myapp.orders',
      DetailType: 'Order Placed',
      Detail: JSON.stringify({
        orderId: 'ORD-003',
        total: 249.99,
        items: [{ sku: 'ITEM-003', quantity: 3 }],
      }),
    },
  ];

  const command = new PutEventsCommand({
    Entries: events,
  });

  try {
    const response = await eventBridgeClient.send(command);
    console.log(`✓ Sent ${events.length} events`);
    console.log(`Failed: ${response.FailedEntryCount || 0}`);
    console.log(`Successful: ${events.length - (response.FailedEntryCount || 0)}`);
  } catch (error) {
    console.error('✗ Failed to send events:', error);
  }
}

sendBatchEvents();
```

**実行:**

```bash
npx ts-node hands-on/01-basic-usage/examples/02-batch-events.ts
```

**ポイント:**

- 1回のPutEvents呼び出しで最大10イベントまで送信可能
- バッチ送信によりコストとレイテンシを削減
- 一部が失敗しても他のイベントは成功する可能性がある

### 2. カスタムイベントバスの使用

#### 2.1 イベントバスの作成

`examples/03-create-event-bus.ts`:

```typescript
import {
  CreateEventBusCommand,
  ListEventBusesCommand,
  DescribeEventBusCommand,
} from '@aws-sdk/client-eventbridge';
import { eventBridgeClient } from '../../src/utils/aws-clients';

async function manageEventBuses() {
  // イベントバスの作成
  console.log('Creating custom event bus...');
  try {
    const createCommand = new CreateEventBusCommand({
      Name: 'my-custom-bus',
    });
    await eventBridgeClient.send(createCommand);
    console.log('✓ Event bus created');
  } catch (error: any) {
    if (error.name === 'ResourceAlreadyExistsException') {
      console.log('Event bus already exists');
    } else {
      throw error;
    }
  }

  // イベントバスの一覧取得
  console.log('\nListing event buses...');
  const listCommand = new ListEventBusesCommand({});
  const listResponse = await eventBridgeClient.send(listCommand);
  console.log('Event buses:');
  listResponse.EventBuses?.forEach((bus) => {
    console.log(`  - ${bus.Name} (${bus.Arn})`);
  });

  // イベントバスの詳細取得
  console.log('\nDescribing event bus...');
  const describeCommand = new DescribeEventBusCommand({
    Name: 'my-custom-bus',
  });
  const describeResponse = await eventBridgeClient.send(describeCommand);
  console.log('Event bus details:', JSON.stringify(describeResponse, null, 2));
}

manageEventBuses();
```

#### 2.2 カスタムイベントバスへのイベント送信

`examples/04-custom-bus-event.ts`:

```typescript
import { PutEventsCommand } from '@aws-sdk/client-eventbridge';
import { eventBridgeClient } from '../../src/utils/aws-clients';

async function sendToCustomBus() {
  const command = new PutEventsCommand({
    Entries: [
      {
        Source: 'com.myapp.payment',
        DetailType: 'Payment Processed',
        Detail: JSON.stringify({
          paymentId: 'PAY-123',
          amount: 99.99,
          currency: 'USD',
          status: 'completed',
        }),
        EventBusName: 'my-custom-bus', // カスタムイベントバスを指定
      },
    ],
  });

  try {
    const response = await eventBridgeClient.send(command);
    console.log('✓ Event sent to custom bus');
    console.log('Response:', JSON.stringify(response, null, 2));
  } catch (error) {
    console.error('✗ Failed:', error);
  }
}

sendToCustomBus();
```

### 3. ルールの作成とイベントパターン

#### 3.1 基本的なルールの作成

`examples/05-create-rule.ts`:

```typescript
import {
  PutRuleCommand,
  PutTargetsCommand,
  ListRulesCommand,
} from '@aws-sdk/client-eventbridge';
import { eventBridgeClient } from '../../src/utils/aws-clients';

async function createBasicRule() {
  // ルールの作成
  console.log('Creating rule...');
  const ruleCommand = new PutRuleCommand({
    Name: 'capture-order-events',
    Description: 'Capture all order placed events',
    State: 'ENABLED',
    EventPattern: JSON.stringify({
      source: ['com.myapp.orders'],
      'detail-type': ['Order Placed'],
    }),
  });

  const ruleResponse = await eventBridgeClient.send(ruleCommand);
  console.log('✓ Rule created:', ruleResponse.RuleArn);

  // ターゲット（CloudWatch Logs）の追加
  console.log('\nAdding CloudWatch Logs target...');
  const targetCommand = new PutTargetsCommand({
    Rule: 'capture-order-events',
    Targets: [
      {
        Id: '1',
        Arn: 'arn:aws:logs:us-east-1:000000000000:log-group:/aws/events/rules',
      },
    ],
  });

  await eventBridgeClient.send(targetCommand);
  console.log('✓ Target added');

  // ルールの一覧確認
  console.log('\nListing all rules...');
  const listCommand = new ListRulesCommand({});
  const listResponse = await eventBridgeClient.send(listCommand);
  console.log('Rules:');
  listResponse.Rules?.forEach((rule) => {
    console.log(`  - ${rule.Name}: ${rule.Description}`);
    console.log(`    State: ${rule.State}`);
    console.log(`    Pattern: ${rule.EventPattern}`);
  });
}

createBasicRule();
```

#### 3.2 高度なイベントパターン

`examples/06-advanced-patterns.ts`:

```typescript
import { PutRuleCommand } from '@aws-sdk/client-eventbridge';
import { eventBridgeClient } from '../../src/utils/aws-clients';

async function createAdvancedRules() {
  // 数値範囲のマッチング
  const highValueOrderRule = new PutRuleCommand({
    Name: 'high-value-orders',
    EventPattern: JSON.stringify({
      source: ['com.myapp.orders'],
      'detail-type': ['Order Placed'],
      detail: {
        total: [{ numeric: ['>=', 1000] }],
      },
    }),
  });
  await eventBridgeClient.send(highValueOrderRule);
  console.log('✓ High value order rule created');

  // プレフィックスマッチング
  const deleteOperationsRule = new PutRuleCommand({
    Name: 'delete-operations',
    EventPattern: JSON.stringify({
      source: ['com.myapp.admin'],
      'detail-type': [{ prefix: 'Delete' }],
    }),
  });
  await eventBridgeClient.send(deleteOperationsRule);
  console.log('✓ Delete operations rule created');

  // Anything-butパターン
  const nonTestEventsRule = new PutRuleCommand({
    Name: 'production-events-only',
    EventPattern: JSON.stringify({
      source: [{ 'anything-but': { prefix: 'test.' } }],
    }),
  });
  await eventBridgeClient.send(nonTestEventsRule);
  console.log('✓ Production events rule created');

  // 存在チェック
  const errorEventsRule = new PutRuleCommand({
    Name: 'error-events',
    EventPattern: JSON.stringify({
      detail: {
        error: [{ exists: true }],
      },
    }),
  });
  await eventBridgeClient.send(errorEventsRule);
  console.log('✓ Error events rule created');
}

createAdvancedRules();
```

### 4. SQSターゲットでイベントを受信

#### 4.1 SQSターゲットの設定

`examples/07-sqs-target.ts`:

```typescript
import {
  PutRuleCommand,
  PutTargetsCommand,
} from '@aws-sdk/client-eventbridge';
import {
  ReceiveMessageCommand,
  GetQueueUrlCommand,
} from '@aws-sdk/client-sqs';
import { eventBridgeClient, sqsClient } from '../../src/utils/aws-clients';

async function setupSQSTarget() {
  // SQS キューのURL取得
  const queueUrlCommand = new GetQueueUrlCommand({
    QueueName: 'eventbridge-test-queue',
  });
  const queueUrlResponse = await sqsClient.send(queueUrlCommand);
  const queueUrl = queueUrlResponse.QueueUrl!;

  console.log('Queue URL:', queueUrl);

  // ルールの作成
  const ruleCommand = new PutRuleCommand({
    Name: 'orders-to-sqs',
    EventPattern: JSON.stringify({
      source: ['com.myapp.orders'],
    }),
  });
  await eventBridgeClient.send(ruleCommand);
  console.log('✓ Rule created');

  // SQSターゲットの追加
  const targetCommand = new PutTargetsCommand({
    Rule: 'orders-to-sqs',
    Targets: [
      {
        Id: '1',
        Arn: 'arn:aws:sqs:us-east-1:000000000000:eventbridge-test-queue',
      },
    ],
  });
  await eventBridgeClient.send(targetCommand);
  console.log('✓ SQS target added');

  console.log('\nSetup complete! You can now:');
  console.log('1. Send events using: npx ts-node examples/02-batch-events.ts');
  console.log('2. Receive messages from SQS');
}

setupSQSTarget();
```

#### 4.2 SQSからメッセージを受信

`examples/08-receive-from-sqs.ts`:

```typescript
import {
  ReceiveMessageCommand,
  DeleteMessageCommand,
  GetQueueUrlCommand,
} from '@aws-sdk/client-sqs';
import { sqsClient } from '../../src/utils/aws-clients';

async function receiveMessages() {
  // キューURLの取得
  const queueUrlCommand = new GetQueueUrlCommand({
    QueueName: 'eventbridge-test-queue',
  });
  const queueUrlResponse = await sqsClient.send(queueUrlCommand);
  const queueUrl = queueUrlResponse.QueueUrl!;

  console.log('Polling for messages...\n');

  const receiveCommand = new ReceiveMessageCommand({
    QueueUrl: queueUrl,
    MaxNumberOfMessages: 10,
    WaitTimeSeconds: 5,
  });

  const response = await sqsClient.send(receiveCommand);

  if (!response.Messages || response.Messages.length === 0) {
    console.log('No messages received');
    return;
  }

  console.log(`Received ${response.Messages.length} messages:\n`);

  for (const message of response.Messages) {
    const body = JSON.parse(message.Body!);
    console.log('Message:', JSON.stringify(body, null, 2));
    console.log('---');

    // メッセージの削除
    if (message.ReceiptHandle) {
      const deleteCommand = new DeleteMessageCommand({
        QueueUrl: queueUrl,
        ReceiptHandle: message.ReceiptHandle,
      });
      await sqsClient.send(deleteCommand);
      console.log('✓ Message deleted\n');
    }
  }
}

receiveMessages();
```

## 演習問題

### 演習1: 条件付きイベント

以下の条件を満たすイベントルールを作成してください:

1. 注文金額が500ドル以上
2. 優先顧客からの注文（detail.customerType === 'premium'）
3. 米国内の配送（detail.country === 'US'）

<details>
<summary>解答例</summary>

```typescript
const rule = new PutRuleCommand({
  Name: 'premium-us-high-value',
  EventPattern: JSON.stringify({
    source: ['com.myapp.orders'],
    'detail-type': ['Order Placed'],
    detail: {
      total: [{ numeric: ['>=', 500] }],
      customerType: ['premium'],
      country: ['US'],
    },
  }),
});
```

</details>

### 演習2: エラーハンドリング

PutEventsが失敗した場合のリトライロジックを実装してください。

<details>
<summary>解答例</summary>

```typescript
async function sendEventWithRetry(event: any, maxRetries = 3) {
  for (let attempt = 1; attempt <= maxRetries; attempt++) {
    try {
      const command = new PutEventsCommand({ Entries: [event] });
      const response = await eventBridgeClient.send(command);

      if (response.FailedEntryCount === 0) {
        console.log('✓ Event sent successfully');
        return response;
      }

      console.log(`Attempt ${attempt} had failures`);
      if (attempt === maxRetries) {
        throw new Error('Max retries reached');
      }
    } catch (error) {
      console.error(`Attempt ${attempt} failed:`, error);
      if (attempt === maxRetries) throw error;

      // Exponential backoff
      await new Promise((resolve) =>
        setTimeout(resolve, Math.pow(2, attempt) * 1000)
      );
    }
  }
}
```

</details>

## まとめ

このハンズオンで学んだこと:

- ✓ イベントの送信方法（単一・バッチ）
- ✓ カスタムイベントバスの作成と使用
- ✓ ルールとイベントパターンの作成
- ✓ SQSターゲットを使ったイベント受信

## 次のステップ

次は [Lambda統合](../02-lambda-integration/README.md) に進んでください。
