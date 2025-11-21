# ハンズオン 05: S3統合

## 学習目標

- S3イベントをEventBridgeで受信
- イベントをS3にアーカイブ
- S3とEventBridgeを使ったデータパイプライン

## ハンズオン内容

### 1. S3イベントの受信

#### 1.1 S3イベント通知の有効化

`examples/01-enable-s3-events.ts`:

```typescript
import { PutBucketNotificationConfigurationCommand } from '@aws-sdk/client-s3';
import { s3Client } from '../../src/utils/aws-clients';

async function enableS3Events() {
  const command = new PutBucketNotificationConfigurationCommand({
    Bucket: 'eventbridge-test-bucket',
    NotificationConfiguration: {
      EventBridgeConfiguration: {},
    },
  });

  await s3Client.send(command);
  console.log('✓ S3 EventBridge notifications enabled');
}

enableS3Events();
```

#### 1.2 S3イベントの処理

`examples/02-handle-s3-events.ts`:

```typescript
import {
  PutRuleCommand,
  PutTargetsCommand,
} from '@aws-sdk/client-eventbridge';
import { eventBridgeClient } from '../../src/utils/aws-clients';

async function setupS3EventHandler() {
  // S3イベントをキャプチャするルール
  const ruleCommand = new PutRuleCommand({
    Name: 'process-s3-uploads',
    EventPattern: JSON.stringify({
      source: ['aws.s3'],
      'detail-type': ['Object Created'],
      detail: {
        bucket: {
          name: ['eventbridge-test-bucket'],
        },
        object: {
          key: [{ prefix: 'uploads/' }],
        },
      },
    }),
  });

  await eventBridgeClient.send(ruleCommand);
  console.log('✓ S3 event rule created');

  // Lambda関数で処理
  const targetCommand = new PutTargetsCommand({
    Rule: 'process-s3-uploads',
    Targets: [
      {
        Id: '1',
        Arn: 'arn:aws:lambda:us-east-1:000000000000:function:s3-file-processor',
      },
    ],
  });

  await eventBridgeClient.send(targetCommand);
  console.log('✓ Lambda target configured');
}

setupS3EventHandler();
```

### 2. イベントのS3アーカイブ

#### 2.1 Kinesis Firehose経由でS3に保存

`examples/03-archive-to-s3.ts`:

```typescript
import {
  PutRuleCommand,
  PutTargetsCommand,
} from '@aws-sdk/client-eventbridge';
import { eventBridgeClient } from '../../src/utils/aws-clients';

async function setupS3Archive() {
  const ruleCommand = new PutRuleCommand({
    Name: 'archive-events-to-s3',
    EventPattern: JSON.stringify({
      source: [{ prefix: 'com.myapp' }],
    }),
  });

  await eventBridgeClient.send(ruleCommand);

  // Kinesis Firehoseをターゲットに設定（LocalStackでは限定的サポート）
  const targetCommand = new PutTargetsCommand({
    Rule: 'archive-events-to-s3',
    Targets: [
      {
        Id: '1',
        Arn: 'arn:aws:firehose:us-east-1:000000000000:deliverystream/events-to-s3',
      },
    ],
  });

  await eventBridgeClient.send(targetCommand);
  console.log('✓ S3 archive configured via Firehose');
}

setupS3Archive();
```

## まとめ

- ✓ S3イベントの受信と処理
- ✓ イベントのS3アーカイブ
- ✓ S3とEventBridgeを使ったデータパイプライン

## 次のステップ

次は [IaCデプロイ](../../iac/README.md) に進んでください。
