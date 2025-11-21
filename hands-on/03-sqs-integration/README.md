# ハンズオン 03: SQS統合

## 学習目標

- EventBridgeからSQSキューにイベントを送信
- FIFOキューでの順序保証
- バッチ処理とバッファリング
- エラーハンドリングとDLQ

## セットアップ

```bash
cd hands-on/03-sqs-integration
npm install
```

## ハンズオン内容

### 1. 標準キューへのイベント配信

#### 1.1 SQSターゲットの設定

`examples/01-standard-queue.ts`:

```typescript
import {
  PutRuleCommand,
  PutTargetsCommand,
} from '@aws-sdk/client-eventbridge';
import { eventBridgeClient } from '../../src/utils/aws-clients';

async function setupStandardQueue() {
  // ルールの作成
  const ruleCommand = new PutRuleCommand({
    Name: 'events-to-sqs',
    Description: 'Send events to SQS for buffering',
    EventPattern: JSON.stringify({
      source: ['com.myapp.orders'],
    }),
  });
  await eventBridgeClient.send(ruleCommand);
  console.log('✓ Rule created');

  // SQSターゲットの追加
  const targetCommand = new PutTargetsCommand({
    Rule: 'events-to-sqs',
    Targets: [
      {
        Id: '1',
        Arn: 'arn:aws:sqs:us-east-1:000000000000:order-processing-queue',
        RetryPolicy: {
          MaximumRetryAttempts: 3,
          MaximumEventAge: 7200,
        },
        DeadLetterConfig: {
          Arn: 'arn:aws:sqs:us-east-1:000000000000:eventbridge-dlq',
        },
      },
    ],
  });
  await eventBridgeClient.send(targetCommand);
  console.log('✓ SQS target configured');
}

setupStandardQueue();
```

#### 1.2 SQSからのバッチ処理

`examples/02-batch-processor.ts`:

```typescript
import {
  ReceiveMessageCommand,
  DeleteMessageBatchCommand,
  GetQueueUrlCommand,
} from '@aws-sdk/client-sqs';
import { sqsClient } from '../../src/utils/aws-clients';

interface ProcessResult {
  success: boolean;
  messageId: string;
  receiptHandle: string;
  error?: string;
}

async function processBatch() {
  const queueUrlCommand = new GetQueueUrlCommand({
    QueueName: 'order-processing-queue',
  });
  const { QueueUrl } = await sqsClient.send(queueUrlCommand);

  console.log('Processing messages in batches...\n');

  while (true) {
    // メッセージを受信（最大10件）
    const receiveCommand = new ReceiveMessageCommand({
      QueueUrl,
      MaxNumberOfMessages: 10,
      WaitTimeSeconds: 10,
      VisibilityTimeout: 30,
    });

    const response = await sqsClient.send(receiveCommand);

    if (!response.Messages || response.Messages.length === 0) {
      console.log('No more messages');
      break;
    }

    console.log(`Received ${response.Messages.length} messages`);

    // 並列処理
    const results = await Promise.all(
      response.Messages.map(async (message) => {
        try {
          const event = JSON.parse(message.Body!);
          await processEvent(event);

          return {
            success: true,
            messageId: message.MessageId!,
            receiptHandle: message.ReceiptHandle!,
          };
        } catch (error: any) {
          console.error(`Failed to process message ${message.MessageId}:`, error.message);
          return {
            success: false,
            messageId: message.MessageId!,
            receiptHandle: message.ReceiptHandle!,
            error: error.message,
          };
        }
      })
    );

    // 成功したメッセージを削除
    const successfulMessages = results.filter((r) => r.success);
    if (successfulMessages.length > 0) {
      const deleteCommand = new DeleteMessageBatchCommand({
        QueueUrl,
        Entries: successfulMessages.map((msg, index) => ({
          Id: index.toString(),
          ReceiptHandle: msg.receiptHandle,
        })),
      });

      await sqsClient.send(deleteCommand);
      console.log(`✓ Deleted ${successfulMessages.length} processed messages\n`);
    }

    // 失敗したメッセージはvisibility timeoutが切れた後に再試行される
    const failedCount = results.filter((r) => !r.success).length;
    if (failedCount > 0) {
      console.log(`⚠ ${failedCount} messages will be retried\n`);
    }
  }
}

async function processEvent(event: any): Promise<void> {
  console.log(`Processing event: ${event['detail-type']}`);
  // ビジネスロジック
  await new Promise((resolve) => setTimeout(resolve, 100));
}

processBatch();
```

### 2. FIFOキューでの順序保証

#### 2.1 FIFOキューの設定

`examples/03-fifo-queue.ts`:

```typescript
import {
  PutRuleCommand,
  PutTargetsCommand,
} from '@aws-sdk/client-eventbridge';
import { CreateQueueCommand } from '@aws-sdk/client-sqs';
import { eventBridgeClient, sqsClient } from '../../src/utils/aws-clients';

async function setupFifoQueue() {
  // FIFOキューの作成
  console.log('Creating FIFO queue...');
  const createQueueCommand = new CreateQueueCommand({
    QueueName: 'order-events.fifo',
    Attributes: {
      FifoQueue: 'true',
      ContentBasedDeduplication: 'true',
      DeduplicationScope: 'messageGroup',
      FifoThroughputLimit: 'perMessageGroupId',
    },
  });

  try {
    await sqsClient.send(createQueueCommand);
    console.log('✓ FIFO queue created');
  } catch (error: any) {
    if (error.name === 'QueueAlreadyExists') {
      console.log('Queue already exists');
    } else {
      throw error;
    }
  }

  // ルールの作成
  const ruleCommand = new PutRuleCommand({
    Name: 'orders-to-fifo',
    EventPattern: JSON.stringify({
      source: ['com.myapp.orders'],
      'detail-type': ['Order Placed', 'Order Updated'],
    }),
  });
  await eventBridgeClient.send(ruleCommand);

  // FIFOキューをターゲットに設定
  const targetCommand = new PutTargetsCommand({
    Rule: 'orders-to-fifo',
    Targets: [
      {
        Id: '1',
        Arn: 'arn:aws:sqs:us-east-1:000000000000:order-events.fifo',
        SqsParameters: {
          MessageGroupId: '$.detail.customerId', // 顧客IDでグループ化
        },
      },
    ],
  });

  await eventBridgeClient.send(targetCommand);
  console.log('✓ FIFO queue target configured');
  console.log('Events from the same customer will be processed in order');
}

setupFifoQueue();
```

### 3. メッセージフィルタリング

#### 3.1 入力変換でメッセージを最適化

`examples/04-message-transformation.ts`:

```typescript
import {
  PutRuleCommand,
  PutTargetsCommand,
} from '@aws-sdk/client-eventbridge';
import { eventBridgeClient } from '../../src/utils/aws-clients';

async function setupWithTransformation() {
  const ruleCommand = new PutRuleCommand({
    Name: 'transformed-to-sqs',
    EventPattern: JSON.stringify({
      source: ['com.myapp.orders'],
    }),
  });
  await eventBridgeClient.send(ruleCommand);

  // 入力変換を使用してSQSメッセージを最適化
  const targetCommand = new PutTargetsCommand({
    Rule: 'transformed-to-sqs',
    Targets: [
      {
        Id: '1',
        Arn: 'arn:aws:sqs:us-east-1:000000000000:order-processing-queue',
        InputTransformer: {
          InputPathsMap: {
            orderId: '$.detail.orderId',
            customerId: '$.detail.customerId',
            total: '$.detail.total',
            timestamp: '$.time',
          },
          InputTemplate: JSON.stringify({
            taskType: 'ORDER_PROCESSING',
            orderId: '<orderId>',
            customerId: '<customerId>',
            amount: '<total>',
            receivedAt: '<timestamp>',
            priority: 'normal',
          }),
        },
      },
    ],
  });

  await eventBridgeClient.send(targetCommand);
  console.log('✓ SQS target with transformation configured');
}

setupWithTransformation();
```

## 演習問題

### 演習1: 優先度付きキュー

高額注文（$1000以上）を優先キューに、通常注文を標準キューに振り分けるルールを作成してください。

### 演習2: バッチサイズの最適化

SQSからのメッセージ受信のバッチサイズとvisibility timeoutを調整して、最適なスループットを実現してください。

## まとめ

- ✓ EventBridgeからSQSへのイベント配信
- ✓ バッチ処理とエラーハンドリング
- ✓ FIFOキューでの順序保証
- ✓ 入力変換によるメッセージ最適化

## 次のステップ

次は [DynamoDB統合](../04-dynamodb-integration/README.md) に進んでください。
