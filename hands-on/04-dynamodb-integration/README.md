# ハンズオン 04: DynamoDB統合

## 学習目標

- イベントをDynamoDBに保存
- イベントストアの構築
- イベントソーシングパターンの実装
- イベント履歴の照会

## ハンズオン内容

### 1. Lambda経由でDynamoDBに保存

#### 1.1 イベントアーカイバLambda関数

`functions/event-archiver/index.ts`:

```typescript
import { EventBridgeEvent } from 'aws-lambda';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, PutCommand } from '@aws-sdk/lib-dynamodb';

const client = new DynamoDBClient({
  endpoint: process.env.AWS_ENDPOINT_URL,
  region: 'us-east-1',
});
const docClient = DynamoDBDocumentClient.from(client);

export const handler = async (event: EventBridgeEvent<string, any>) => {
  console.log('Archiving event to DynamoDB:', event.id);

  const item = {
    eventId: event.id,
    eventType: event['detail-type'],
    source: event.source,
    timestamp: new Date(event.time).getTime(),
    detail: event.detail,
    region: event.region,
    account: event.account,
    resources: event.resources,
    archivedAt: Date.now(),
  };

  const command = new PutCommand({
    TableName: 'Events',
    Item: item,
  });

  try {
    await docClient.send(command);
    console.log('✓ Event archived successfully');

    return {
      statusCode: 200,
      body: JSON.stringify({ message: 'Event archived', eventId: event.id }),
    };
  } catch (error) {
    console.error('Failed to archive event:', error);
    throw error;
  }
};
```

#### 1.2 イベントアーカイバの設定

`examples/01-setup-archiver.ts`:

```typescript
import {
  PutRuleCommand,
  PutTargetsCommand,
} from '@aws-sdk/client-eventbridge';
import { eventBridgeClient } from '../../src/utils/aws-clients';

async function setupEventArchiver() {
  // すべてのイベントをキャプチャするルール
  const ruleCommand = new PutRuleCommand({
    Name: 'archive-all-events',
    Description: 'Archive all events to DynamoDB',
    State: 'ENABLED',
    EventPattern: JSON.stringify({
      source: [{ prefix: 'com.myapp' }],
    }),
  });

  await eventBridgeClient.send(ruleCommand);
  console.log('✓ Archive rule created');

  // Lambda関数をターゲットに設定
  const targetCommand = new PutTargetsCommand({
    Rule: 'archive-all-events',
    Targets: [
      {
        Id: '1',
        Arn: 'arn:aws:lambda:us-east-1:000000000000:function:event-archiver',
      },
    ],
  });

  await eventBridgeClient.send(targetCommand);
  console.log('✓ Archiver target configured');
}

setupEventArchiver();
```

### 2. イベントソーシングパターン

#### 2.1 集約の再構築

`examples/02-event-sourcing.ts`:

```typescript
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, QueryCommand } from '@aws-sdk/lib-dynamodb';
import { dynamoDBClient } from '../../src/utils/aws-clients';

const docClient = DynamoDBDocumentClient.from(dynamoDBClient);

interface OrderState {
  orderId: string;
  status: string;
  total: number;
  items: any[];
  history: any[];
}

async function rebuildOrderState(orderId: string): Promise<OrderState> {
  // DynamoDBからイベント履歴を取得
  const command = new QueryCommand({
    TableName: 'Events',
    IndexName: 'OrderIdIndex', // GSIが必要
    KeyConditionExpression: 'orderId = :orderId',
    ExpressionAttributeValues: {
      ':orderId': orderId,
    },
    ScanIndexForward: true, // 時系列順
  });

  const response = await docClient.send(command);
  const events = response.Items || [];

  // イベントから現在の状態を再構築
  const state: OrderState = {
    orderId,
    status: 'unknown',
    total: 0,
    items: [],
    history: [],
  };

  for (const event of events) {
    state.history.push({
      type: event.eventType,
      timestamp: event.timestamp,
    });

    switch (event.eventType) {
      case 'Order Placed':
        state.status = 'placed';
        state.total = event.detail.total;
        state.items = event.detail.items;
        break;

      case 'Payment Processed':
        state.status = 'paid';
        break;

      case 'Order Shipped':
        state.status = 'shipped';
        break;

      case 'Order Delivered':
        state.status = 'delivered';
        break;

      case 'Order Cancelled':
        state.status = 'cancelled';
        break;
    }
  }

  return state;
}

async function example() {
  const orderId = 'ORD-001';
  const orderState = await rebuildOrderState(orderId);

  console.log('Order State:', JSON.stringify(orderState, null, 2));
  console.log(`\nOrder ${orderId} is currently: ${orderState.status}`);
  console.log(`Total events: ${orderState.history.length}`);
}

example();
```

### 3. イベント履歴の照会

#### 3.1 時系列クエリ

`examples/03-query-events.ts`:

```typescript
import { DynamoDBDocumentClient, QueryCommand } from '@aws-sdk/lib-dynamodb';
import { dynamoDBClient } from '../../src/utils/aws-clients';

const docClient = DynamoDBDocumentClient.from(dynamoDBClient);

async function queryEventsByType(
  eventType: string,
  startTime: Date,
  endTime: Date
) {
  const command = new QueryCommand({
    TableName: 'EventArchive',
    KeyConditionExpression:
      'eventType = :eventType AND #ts BETWEEN :start AND :end',
    ExpressionAttributeNames: {
      '#ts': 'timestamp',
    },
    ExpressionAttributeValues: {
      ':eventType': eventType,
      ':start': startTime.getTime(),
      ':end': endTime.getTime(),
    },
  });

  const response = await docClient.send(command);
  return response.Items || [];
}

async function example() {
  const now = new Date();
  const oneDayAgo = new Date(now.getTime() - 24 * 60 * 60 * 1000);

  const events = await queryEventsByType('Order Placed', oneDayAgo, now);

  console.log(`Found ${events.length} order events in the last 24 hours`);

  // 統計情報
  const totalRevenue = events.reduce((sum, event) => {
    return sum + (event.detail.total || 0);
  }, 0);

  console.log(`Total revenue: $${totalRevenue.toFixed(2)}`);
}

example();
```

## まとめ

- ✓ イベントのDynamoDB保存
- ✓ イベントソーシングパターン
- ✓ 集約の再構築
- ✓ イベント履歴の照会

## 次のステップ

次は [S3統合](../05-s3-integration/README.md) に進んでください。
