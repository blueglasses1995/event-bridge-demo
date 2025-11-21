# EventBridge 各機能詳細

## 1. イベントパターンマッチング詳細

### 1.1 基本的なマッチング

#### 完全一致 (Exact Match)

```json
{
  "source": ["aws.ec2"],
  "detail-type": ["EC2 Instance State-change Notification"]
}
```

**動作:**
- 配列内のいずれかの値と完全に一致
- 大文字小文字を区別

#### 複数値のOR条件

```json
{
  "detail": {
    "state": ["running", "stopped", "terminated"]
  }
}
```

### 1.2 高度なマッチングパターン

#### Prefix マッチング

```json
{
  "detail": {
    "eventName": [{
      "prefix": "Delete"
    }]
  }
}
```

**例:** `DeleteUser`, `DeleteRole`, `DeletePolicy` すべてにマッチ

#### Suffix マッチング

```json
{
  "source": [{
    "suffix": ".orders"
  }]
}
```

**例:** `com.myapp.orders`, `prod.orders` にマッチ

#### Anything-but パターン

```json
{
  "detail": {
    "state": [{
      "anything-but": ["terminated", "terminating"]
    }]
  }
}
```

**例:** `terminated`, `terminating` 以外のすべての状態にマッチ

複数値の除外:
```json
{
  "detail": {
    "state": [{
      "anything-but": {
        "prefix": "temp"
      }
    }]
  }
}
```

#### 数値マッチング

```json
{
  "detail": {
    "temperature": [{
      "numeric": [">=", 70, "<=", 100]
    }]
  }
}
```

**サポートされる演算子:**
- `>` (より大きい)
- `>=` (以上)
- `<` (より小さい)
- `<=` (以下)
- `=` (等しい)

**範囲指定:**
```json
{
  "detail": {
    "price": [
      { "numeric": [">", 0, "<=", 100] },
      { "numeric": [">", 1000] }
    ]
  }
}
```

上記は `0 < price <= 100` または `price > 1000` にマッチ

#### 存在チェック

```json
{
  "detail": {
    "errorCode": [{ "exists": true }]
  }
}
```

フィールドが存在しないことを確認:
```json
{
  "detail": {
    "errorCode": [{ "exists": false }]
  }
}
```

#### IPアドレスマッチング

```json
{
  "detail": {
    "sourceIPAddress": [{
      "cidr": "10.0.0.0/24"
    }]
  }
}
```

### 1.3 複雑な組み合わせ

#### AND条件 (ネストされたフィールド)

```json
{
  "source": ["aws.ec2"],
  "detail-type": ["EC2 Instance State-change Notification"],
  "detail": {
    "state": ["running"],
    "instance-type": ["t2.micro", "t2.small"]
  }
}
```

すべての条件を満たす必要がある (AND)

#### OR条件の実装

複数のルールを作成するか、配列を使用:

```json
{
  "detail": {
    "$or": [
      {
        "state": ["running"],
        "cpu": [{ "numeric": [">", 80] }]
      },
      {
        "state": ["stopped"],
        "reason": ["User Request"]
      }
    ]
  }
}
```

**注意:** EventBridgeは直接的な `$or` をサポートしていません。
複数のルールを作成することを推奨します。

### 1.4 パターンのテスト

AWS CLIでパターンをテスト:

```bash
aws events test-event-pattern \
  --event-pattern '{"source":["aws.ec2"]}' \
  --event '{
    "version": "0",
    "id": "test-id",
    "source": "aws.ec2",
    "detail-type": "EC2 Instance State-change Notification",
    "detail": {}
  }'
```

## 2. ターゲット設定の詳細

### 2.1 Lambdaターゲット

#### 基本設定

```json
{
  "Arn": "arn:aws:lambda:us-east-1:123456789012:function:MyFunction",
  "Id": "1"
}
```

#### リトライポリシー

```json
{
  "Arn": "arn:aws:lambda:us-east-1:123456789012:function:MyFunction",
  "RetryPolicy": {
    "MaximumRetryAttempts": 2,
    "MaximumEventAge": 3600
  }
}
```

- **MaximumRetryAttempts**: 0-185 (デフォルト: 185)
- **MaximumEventAge**: 60-86400秒 (デフォルト: 86400 = 24時間)

#### Dead Letter Queue

```json
{
  "Arn": "arn:aws:lambda:us-east-1:123456789012:function:MyFunction",
  "DeadLetterConfig": {
    "Arn": "arn:aws:sqs:us-east-1:123456789012:MyDLQ"
  }
}
```

### 2.2 SQSターゲット

#### 標準キュー

```json
{
  "Arn": "arn:aws:sqs:us-east-1:123456789012:MyQueue",
  "MessageGroupId": "default"
}
```

#### FIFOキュー

```json
{
  "Arn": "arn:aws:sqs:us-east-1:123456789012:MyQueue.fifo",
  "SqsParameters": {
    "MessageGroupId": "$.detail.orderId"
  }
}
```

**MessageGroupId** は動的に設定可能:
- JSONPath を使用してイベントから抽出
- 同じグループIDのメッセージは順序保証

### 2.3 Step Functionsターゲット

```json
{
  "Arn": "arn:aws:states:us-east-1:123456789012:stateMachine:MyStateMachine",
  "RoleArn": "arn:aws:iam::123456789012:role/MyRole",
  "Input": "{\"orderId\": \"$.detail.orderId\"}"
}
```

### 2.4 Kinesis Streamsターゲット

```json
{
  "Arn": "arn:aws:kinesis:us-east-1:123456789012:stream/MyStream",
  "KinesisParameters": {
    "PartitionKeyPath": "$.detail.userId"
  }
}
```

**PartitionKeyPath**:
- シャード分散のキー
- JSONPathで動的に指定

### 2.5 Firehoseターゲット

```json
{
  "Arn": "arn:aws:firehose:us-east-1:123456789012:deliverystream/MyStream"
}
```

S3、Redshift、Elasticsearchにデータを配信

### 2.6 ECSタスクターゲット

```json
{
  "Arn": "arn:aws:ecs:us-east-1:123456789012:cluster/MyCluster",
  "EcsParameters": {
    "TaskDefinitionArn": "arn:aws:ecs:us-east-1:123456789012:task-definition/MyTask:1",
    "TaskCount": 1,
    "LaunchType": "FARGATE",
    "NetworkConfiguration": {
      "awsvpcConfiguration": {
        "Subnets": ["subnet-12345"],
        "SecurityGroups": ["sg-12345"],
        "AssignPublicIp": "DISABLED"
      }
    }
  }
}
```

### 2.7 API Destinationターゲット

```json
{
  "Arn": "arn:aws:events:us-east-1:123456789012:api-destination/MyDestination",
  "HttpParameters": {
    "HeaderParameters": {
      "X-Custom-Header": "$.detail.customValue"
    },
    "QueryStringParameters": {
      "userId": "$.detail.userId"
    }
  }
}
```

## 3. 入力変換の詳細

### 3.1 基本的な変換

#### フィールドの抽出

```json
{
  "InputPathsMap": {
    "instance": "$.detail.instance-id",
    "state": "$.detail.state",
    "time": "$.time"
  },
  "InputTemplate": "{\"instanceId\":\"<instance>\",\"newState\":\"<state>\",\"timestamp\":\"<time>\"}"
}
```

**入力:**
```json
{
  "detail": {
    "instance-id": "i-1234567890abcdef0",
    "state": "running"
  },
  "time": "2023-11-21T10:00:00Z"
}
```

**出力:**
```json
{
  "instanceId": "i-1234567890abcdef0",
  "newState": "running",
  "timestamp": "2023-11-21T10:00:00Z"
}
```

### 3.2 静的な値の追加

```json
{
  "InputTemplate": "{\"message\":\"Instance <instance> is <state>\",\"alertLevel\":\"INFO\"}"
}
```

### 3.3 JSON文字列のエスケープ

```json
{
  "InputPathsMap": {
    "detail": "$.detail"
  },
  "InputTemplate": "{\"rawDetail\":\"<aws.events.event.json>\"}"
}
```

`<aws.events.event.json>` は元のイベント全体をJSON文字列としてエスケープ

### 3.4 複雑なテンプレート

```json
{
  "InputPathsMap": {
    "orderId": "$.detail.orderId",
    "items": "$.detail.items",
    "total": "$.detail.total",
    "customer": "$.detail.customer"
  },
  "InputTemplate": "{\n  \"notification\": {\n    \"title\": \"New Order\",\n    \"body\": \"Order <orderId> for $<total>\",\n    \"data\": {\n      \"orderId\": \"<orderId>\",\n      \"customerName\": \"<customer>\",\n      \"items\": <items>\n    }\n  }\n}"
}
```

**注意:** ネストされたオブジェクトや配列はそのまま挿入される

### 3.5 条件付き変換

EventBridge自体は条件付き変換をサポートしていません。
代わりに以下の方法を使用:

1. **複数のルールを作成**
```json
// ルール1: 高額注文用
{
  "source": ["orders"],
  "detail": {
    "total": [{ "numeric": [">", 1000] }]
  }
}

// ルール2: 通常注文用
{
  "source": ["orders"],
  "detail": {
    "total": [{ "numeric": ["<=", 1000] }]
  }
}
```

2. **Lambda関数で変換**

## 4. スケジュール設定の詳細

### 4.1 Rate式

**構文:** `rate(value unit)`

**例:**
```
rate(5 minutes)    # 5分ごと
rate(1 hour)       # 1時間ごと
rate(1 day)        # 1日ごと
```

**制約:**
- value は正の整数
- unit は `minute(s)`, `hour(s)`, `day(s)` のいずれか
- value が 1 より大きい場合は複数形を使用

### 4.2 Cron式

**構文:** `cron(Minutes Hours Day-of-month Month Day-of-week Year)`

**フィールド:**
| フィールド | 値 | ワイルドカード |
|-----------|---|---------------|
| Minutes | 0-59 | , - * / |
| Hours | 0-23 | , - * / |
| Day-of-month | 1-31 | , - * ? / L W |
| Month | 1-12 or JAN-DEC | , - * / |
| Day-of-week | 1-7 or SUN-SAT | , - * ? L # |
| Year | 1970-2199 | , - * / |

**特殊文字:**
- `*` - すべての値
- `?` - 指定なし (Day-of-month または Day-of-week のいずれかに必須)
- `-` - 範囲 (例: 10-12)
- `,` - 複数値 (例: MON,WED,FRI)
- `/` - 増分 (例: 0/15 は 0,15,30,45)
- `L` - 最後 (月の最終日、週の最終日)
- `W` - 平日 (最も近い平日)
- `#` - N番目 (例: 3#2 は第2火曜日)

**例:**

```bash
# 毎日午前9時 (UTC)
cron(0 9 * * ? *)

# 平日の午前9時から午後5時まで、15分ごと
cron(0/15 9-17 ? * MON-FRI *)

# 毎月1日と15日の午前0時
cron(0 0 1,15 * ? *)

# 毎月最終日の午後11時59分
cron(59 23 L * ? *)

# 毎月第1月曜日の午前10時
cron(0 10 ? * 2#1 *)

# 平日の正午
cron(0 12 ? * MON-FRI *)

# 毎週日曜日の午前3時
cron(0 3 ? * SUN *)
```

**タイムゾーン:**
- すべてのスケジュールはUTC
- ローカルタイムを考慮して調整が必要

```javascript
// 日本時間 (JST = UTC+9) の午前9時は UTC午前0時
cron(0 0 * * ? *)
```

### 4.3 スケジュールのベストプラクティス

1. **分散実行**
```bash
# ❌ 悪い例: すべてのジョブが同時実行
cron(0 0 * * ? *)

# ✅ 良い例: ジョブを分散
cron(5 0 * * ? *)  # Job A
cron(15 0 * * ? *) # Job B
cron(25 0 * * ? *) # Job C
```

2. **リトライ戦略**
```json
{
  "ScheduleExpression": "rate(5 minutes)",
  "RetryPolicy": {
    "MaximumRetryAttempts": 3,
    "MaximumEventAge": 900
  }
}
```

3. **冪等性の確保**
```javascript
exports.handler = async (event) => {
  // 実行IDを使用して重複実行を防ぐ
  const executionId = event.id;

  // DynamoDBで実行履歴をチェック
  const existing = await checkExecution(executionId);
  if (existing) {
    console.log('Already executed');
    return;
  }

  // 処理を実行
  await processJob();

  // 実行を記録
  await recordExecution(executionId);
};
```

## 5. セキュリティのベストプラクティス

### 5.1 最小権限の原則

**イベント送信者のポリシー:**
```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": "events:PutEvents",
    "Resource": "arn:aws:events:us-east-1:123456789012:event-bus/orders-bus",
    "Condition": {
      "StringEquals": {
        "events:source": ["com.myapp.orders"]
      }
    }
  }]
}
```

**ターゲット実行ロール:**
```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": "lambda:InvokeFunction",
    "Resource": "arn:aws:lambda:us-east-1:123456789012:function:OrderProcessor"
  }]
}
```

### 5.2 暗号化

**カスタムKMSキーの使用:**

```bash
# KMSキーの作成
aws kms create-key \
  --description "EventBridge encryption key" \
  --key-policy file://key-policy.json

# イベントバスにKMSキーを関連付け
aws events create-event-bus \
  --name secure-bus \
  --kms-key-identifier arn:aws:kms:us-east-1:123456789012:key/12345678-1234-1234-1234-123456789012
```

**key-policy.json:**
```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "Enable IAM User Permissions",
      "Effect": "Allow",
      "Principal": {
        "AWS": "arn:aws:iam::123456789012:root"
      },
      "Action": "kms:*",
      "Resource": "*"
    },
    {
      "Sid": "Allow EventBridge to use the key",
      "Effect": "Allow",
      "Principal": {
        "Service": "events.amazonaws.com"
      },
      "Action": [
        "kms:Decrypt",
        "kms:GenerateDataKey"
      ],
      "Resource": "*"
    }
  ]
}
```

### 5.3 リソースベースポリシー

**クロスアカウントアクセスの制限:**

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Sid": "AllowSpecificAccount",
    "Effect": "Allow",
    "Principal": {
      "AWS": "arn:aws:iam::111111111111:root"
    },
    "Action": "events:PutEvents",
    "Resource": "arn:aws:events:us-east-1:123456789012:event-bus/shared-bus",
    "Condition": {
      "StringEquals": {
        "events:source": ["com.partner.app"]
      }
    }
  }]
}
```

### 5.4 監査とコンプライアンス

**CloudTrailログの有効化:**

```bash
aws cloudtrail create-trail \
  --name eventbridge-audit \
  --s3-bucket-name my-audit-bucket \
  --is-multi-region-trail

aws cloudtrail start-logging \
  --name eventbridge-audit
```

**重要なイベントのアラート:**

```json
{
  "source": ["aws.events"],
  "detail-type": ["AWS API Call via CloudTrail"],
  "detail": {
    "eventName": [
      "DeleteRule",
      "RemoveTargets",
      "PutPermission"
    ]
  }
}
```

## 6. トラブルシューティング

### 6.1 イベントがターゲットに届かない

**チェックリスト:**

1. **イベントパターンを確認**
```bash
aws events test-event-pattern \
  --event-pattern file://pattern.json \
  --event file://event.json
```

2. **CloudWatch Logsを確認**
```bash
aws logs tail /aws/events/my-rule --follow
```

3. **メトリクスを確認**
```bash
aws cloudwatch get-metric-statistics \
  --namespace AWS/Events \
  --metric-name TriggeredRules \
  --dimensions Name=RuleName,Value=my-rule \
  --start-time 2023-11-21T00:00:00Z \
  --end-time 2023-11-21T23:59:59Z \
  --period 3600 \
  --statistics Sum
```

4. **IAMパーミッションを確認**
```bash
aws iam simulate-principal-policy \
  --policy-source-arn arn:aws:iam::123456789012:role/EventBridgeRole \
  --action-names lambda:InvokeFunction \
  --resource-arns arn:aws:lambda:us-east-1:123456789012:function:MyFunction
```

### 6.2 DLQの設定と監視

```javascript
// DLQからメッセージを処理
exports.handler = async (event) => {
  for (const record of event.Records) {
    const failedEvent = JSON.parse(record.body);

    console.log('Failed event:', failedEvent);

    // エラー分析
    const errorInfo = {
      eventId: failedEvent.id,
      attempts: record.attributes.ApproximateReceiveCount,
      failureTime: record.attributes.SentTimestamp,
      reason: 'Unknown' // 詳細なエラー情報があれば追加
    };

    // エラーログを保存
    await saveErrorLog(errorInfo);

    // アラートを送信
    if (errorInfo.attempts > 3) {
      await sendAlert(errorInfo);
    }
  }
};
```

### 6.3 パフォーマンスの最適化

**並列処理:**
```javascript
// Lambda関数での並列処理
exports.handler = async (event) => {
  const detail = event.detail;

  // 独立したタスクを並列実行
  const [result1, result2, result3] = await Promise.all([
    processInventory(detail),
    sendNotification(detail),
    updateAnalytics(detail)
  ]);

  return { result1, result2, result3 };
};
```

**バッチ処理:**
```javascript
// SQSでバッファリングしてバッチ処理
exports.handler = async (event) => {
  const records = event.Records;

  // レコードをグループ化
  const grouped = records.reduce((acc, record) => {
    const detail = JSON.parse(record.body).detail;
    const key = detail.customerId;
    if (!acc[key]) acc[key] = [];
    acc[key].push(detail);
    return acc;
  }, {});

  // グループごとに処理
  await Promise.all(
    Object.entries(grouped).map(([customerId, orders]) =>
      processCustomerOrders(customerId, orders)
    )
  );
};
```

## 次のステップ

カリキュラムを完了しました。次は以下のセクションに進んでください:

1. [ローカル開発環境のセットアップ](../setup/local-development.md)
2. [ハンズオン教材](../../hands-on/01-basic-usage/README.md)
