# EventBridge 機能一覧

## 1. コア機能

### 1.1 イベントバス (Event Bus)

イベントをルーティングする中央ハブ

**種類:**
- **デフォルトイベントバス**: AWSサービスからのイベントを受信
- **カスタムイベントバス**: アプリケーション固有のイベント用
- **パートナーイベントバス**: SaaSプロバイダーからのイベント用

**主な機能:**
- イベントの受信と配信
- クロスアカウントアクセス
- クロスリージョンイベント転送
- イベントのフィルタリング

**制限:**
- イベントバス数: 100/アカウント/リージョン
- イベントサイズ: 最大256KB

### 1.2 ルール (Rules)

イベントをターゲットにルーティングする設定

**機能:**
- イベントパターンマッチング
- スケジュール実行 (cron/rate)
- 複数ターゲットへの配信
- 入力変換

**ルールの種類:**

#### イベントパターンルール
```json
{
  "source": ["aws.ec2"],
  "detail-type": ["EC2 Instance State-change Notification"],
  "detail": {
    "state": ["running"]
  }
}
```

#### スケジュールルール
```
Rate式: rate(5 minutes)
Cron式: cron(0 12 * * ? *)
```

**制限:**
- ルール数: 300/イベントバス (引き上げ可能)
- ターゲット数: 5/ルール

### 1.3 ターゲット (Targets)

イベントを処理するAWSサービスまたはリソース

**サポートされるターゲット (20+):**

| カテゴリ | ターゲット | 用途 |
|---------|----------|------|
| コンピューティング | Lambda | イベント処理、ビジネスロジック |
| | ECS Task | コンテナベースの処理 |
| | Batch Job | バッチ処理 |
| メッセージング | SQS | キューイング、バッファリング |
| | SNS | 通知、Fan-out |
| | Kinesis Data Streams | ストリーム処理 |
| | Kinesis Data Firehose | データレイク連携 |
| ワークフロー | Step Functions | 複雑なワークフロー |
| | EventBridge Event Bus | イベントの転送 |
| | API Gateway | HTTP/REST API呼び出し |
| データベース | DynamoDB | 直接書き込み (限定的) |
| 開発ツール | CodePipeline | CI/CD トリガー |
| | CodeBuild | ビルドの実行 |
| その他 | Systems Manager | 運用タスク |
| | EC2 CreateSnapshot | スナップショット作成 |
| | CloudWatch Logs | ログ記録 |

**ターゲット設定例:**

```json
{
  "Arn": "arn:aws:lambda:us-east-1:123456789012:function:MyFunction",
  "RoleArn": "arn:aws:iam::123456789012:role/MyRole",
  "RetryPolicy": {
    "MaximumRetryAttempts": 2,
    "MaximumEventAge": 3600
  },
  "DeadLetterConfig": {
    "Arn": "arn:aws:sqs:us-east-1:123456789012:my-dlq"
  }
}
```

### 1.4 イベント (Events)

システム内で発生する状態変化を表すJSON形式のメッセージ

**標準フィールド:**
- `version`: 常に "0"
- `id`: UUID形式の一意識別子
- `detail-type`: イベントタイプの説明
- `source`: イベントの発生元
- `account`: AWSアカウントID
- `time`: ISO 8601タイムスタンプ
- `region`: AWSリージョン
- `resources`: 関連リソースのARN配列
- `detail`: イベント固有の詳細情報

**カスタムイベント例:**

```json
{
  "version": "0",
  "id": "uuid-1234",
  "detail-type": "Order Placed",
  "source": "com.myapp.orders",
  "account": "123456789012",
  "time": "2023-11-21T10:00:00Z",
  "region": "us-east-1",
  "resources": [],
  "detail": {
    "orderId": "ORD-123",
    "customerId": "CUST-456",
    "total": 99.99,
    "items": [
      { "sku": "ITEM-001", "quantity": 2 }
    ]
  }
}
```

## 2. 高度な機能

### 2.1 スキーマレジストリ (Schema Registry)

イベント構造の定義と管理

**機能:**
- イベントスキーマの自動検出
- スキーマバージョニング
- コード生成 (Java, Python, TypeScript)
- スキーマ検証

**ユースケース:**
- イベント構造の文書化
- 型安全なコード生成
- 後方互換性の管理
- チーム間の契約定義

**スキーマ例:**

```json
{
  "openapi": "3.0.0",
  "info": {
    "version": "1.0.0",
    "title": "Order"
  },
  "paths": {},
  "components": {
    "schemas": {
      "OrderPlaced": {
        "type": "object",
        "required": ["orderId", "customerId", "total"],
        "properties": {
          "orderId": { "type": "string" },
          "customerId": { "type": "string" },
          "total": { "type": "number" }
        }
      }
    }
  }
}
```

**コード生成:**

```bash
# AWS CLIでコード生成
aws schemas get-code-binding-source \
  --language TypeScript \
  --registry-name discovered-schemas \
  --schema-name myapp.Order@OrderPlaced
```

### 2.2 イベントアーカイブ (Event Archive)

イベントの長期保存

**機能:**
- イベントの自動アーカイブ
- 保持期間の設定 (無制限または日数指定)
- イベントパターンによるフィルタリング
- 暗号化

**設定例:**

```json
{
  "ArchiveName": "order-events-archive",
  "EventSourceArn": "arn:aws:events:us-east-1:123456789012:event-bus/default",
  "Description": "All order related events",
  "EventPattern": {
    "source": ["com.myapp.orders"]
  },
  "RetentionDays": 90
}
```

**ユースケース:**
- 監査とコンプライアンス
- デバッグと分析
- ディザスタリカバリ
- イベントリプレイの準備

### 2.3 イベントリプレイ (Event Replay)

アーカイブからイベントを再送信

**機能:**
- 特定期間のイベントを再生
- 新しいイベントバスに送信
- テストと開発環境での利用
- 障害からの復旧

**リプレイ設定:**

```json
{
  "ReplayName": "order-replay-2023-11",
  "EventSourceArn": "arn:aws:events:us-east-1:123456789012:archive/order-events-archive",
  "EventStartTime": "2023-11-01T00:00:00Z",
  "EventEndTime": "2023-11-30T23:59:59Z",
  "Destination": {
    "Arn": "arn:aws:events:us-east-1:123456789012:event-bus/replay-bus"
  }
}
```

**ユースケース:**
- バグ修正後のイベント再処理
- 新機能のバックフィル
- テスト環境へのデータコピー
- What-if分析

### 2.4 入力変換 (Input Transformation)

ターゲットに送信する前にイベントを変換

**機能:**
- JSONPathを使用したフィールド抽出
- テンプレートを使用したフォーマット変更
- 静的な値の追加
- ターゲット固有のフォーマット対応

**変換例:**

```json
{
  "InputPathsMap": {
    "orderId": "$.detail.orderId",
    "total": "$.detail.total",
    "timestamp": "$.time"
  },
  "InputTemplate": "{\"message\": \"Order <orderId> placed for $<total> at <timestamp>\"}"
}
```

**結果:**
```json
{
  "message": "Order ORD-123 placed for $99.99 at 2023-11-21T10:00:00Z"
}
```

### 2.5 API Destinations

HTTPエンドポイントへのイベント送信

**機能:**
- 外部APIへの直接送信
- OAuth認証のサポート
- Basic認証、APIキー認証
- レート制限の管理

**設定例:**

```json
{
  "Name": "MyWebhook",
  "InvocationEndpoint": "https://api.example.com/webhook",
  "HttpMethod": "POST",
  "InvocationRateLimitPerSecond": 10,
  "ConnectionArn": "arn:aws:events:us-east-1:123456789012:connection/my-connection"
}
```

**接続設定 (OAuth):**

```json
{
  "Name": "my-connection",
  "AuthorizationType": "OAUTH_CLIENT_CREDENTIALS",
  "AuthParameters": {
    "OAuthParameters": {
      "ClientParameters": {
        "ClientID": "my-client-id"
      },
      "AuthorizationEndpoint": "https://auth.example.com/oauth/authorize",
      "HttpMethod": "POST"
    }
  }
}
```

**ユースケース:**
- Slack, Microsoft Teamsへの通知
- 外部SaaSへのデータ同期
- Webhookの実装
- カスタムHTTP APIの呼び出し

### 2.6 クロスアカウントイベント

複数のAWSアカウント間でイベントを共有

**設定:**

**送信側 (Account A):**
```json
{
  "Rules": [{
    "Name": "send-to-account-b",
    "Targets": [{
      "Arn": "arn:aws:events:us-east-1:ACCOUNT_B:event-bus/shared-bus",
      "RoleArn": "arn:aws:iam::ACCOUNT_A:role/CrossAccountRole"
    }]
  }]
}
```

**受信側 (Account B) - リソースポリシー:**
```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Sid": "AllowAccountA",
    "Effect": "Allow",
    "Principal": {
      "AWS": "arn:aws:iam::ACCOUNT_A:root"
    },
    "Action": "events:PutEvents",
    "Resource": "arn:aws:events:us-east-1:ACCOUNT_B:event-bus/shared-bus"
  }]
}
```

**ユースケース:**
- 中央ログ集約
- マルチアカウントガバナンス
- 共有サービスの通知
- セキュリティイベントの集約

### 2.7 タグベースのポリシー

タグを使用したリソース管理とアクセス制御

**タグ例:**
```json
{
  "Tags": [
    { "Key": "Environment", "Value": "Production" },
    { "Key": "Team", "Value": "Orders" },
    { "Key": "CostCenter", "Value": "Engineering" }
  ]
}
```

**タグベースIAMポリシー:**
```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": "events:*",
    "Resource": "*",
    "Condition": {
      "StringEquals": {
        "aws:ResourceTag/Team": "Orders"
      }
    }
  }]
}
```

## 3. セキュリティ機能

### 3.1 IAM統合

**アクション:**
- `events:PutEvents` - イベントの送信
- `events:PutRule` - ルールの作成
- `events:PutTargets` - ターゲットの追加
- `events:DescribeRule` - ルールの参照
- `events:DeleteRule` - ルールの削除

**最小権限ポリシー例:**
```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": "events:PutEvents",
    "Resource": "arn:aws:events:us-east-1:123456789012:event-bus/orders-bus"
  }]
}
```

### 3.2 暗号化

- **転送中**: TLS 1.2以上
- **保管中**: AWS KMSを使用したオプションの暗号化

```json
{
  "EventBusName": "secure-bus",
  "KmsKeyIdentifier": "arn:aws:kms:us-east-1:123456789012:key/12345678-1234-1234-1234-123456789012"
}
```

### 3.3 VPCエンドポイント

プライベートネットワーク経由でEventBridgeにアクセス

```bash
aws ec2 create-vpc-endpoint \
  --vpc-id vpc-12345678 \
  --service-name com.amazonaws.us-east-1.events \
  --route-table-ids rtb-12345678
```

### 3.4 CloudTrail統合

すべてのAPI呼び出しを記録

**記録される操作:**
- PutEvents
- PutRule
- PutTargets
- DeleteRule
- すべての管理操作

## 4. 監視とオブザーバビリティ

### 4.1 CloudWatch Metrics

**自動メトリクス:**
- `Invocations` - ターゲット呼び出し回数
- `FailedInvocations` - 失敗した呼び出し
- `TriggeredRules` - トリガーされたルール
- `ThrottledRules` - スロットルされたルール
- `MatchedEvents` - マッチしたイベント数

**カスタムメトリクス:**
```javascript
await cloudwatch.putMetricData({
  Namespace: 'MyApp/Events',
  MetricData: [{
    MetricName: 'OrderEventsProcessed',
    Value: 1,
    Unit: 'Count',
    Dimensions: [
      { Name: 'EventType', Value: 'OrderPlaced' }
    ]
  }]
});
```

### 4.2 CloudWatch Logs統合

デバッグ用にイベントをログに記録

```json
{
  "Targets": [{
    "Arn": "arn:aws:logs:us-east-1:123456789012:log-group:/aws/events/orders",
    "Id": "1"
  }]
}
```

### 4.3 X-Ray統合

分散トレーシング

```javascript
const AWSXRay = require('aws-xray-sdk-core');
const AWS = AWSXRay.captureAWS(require('aws-sdk'));
const eventBridge = new AWS.EventBridge();

// イベント送信がX-Rayでトレースされる
await eventBridge.putEvents({ Entries: [...] }).promise();
```

## 5. パフォーマンスとスケーリング

### 5.1 制限とクォータ

| 項目 | デフォルト | 引き上げ可能 |
|------|----------|-------------|
| PutEvents リクエストレート | 10,000/秒 | ✓ |
| PutEvents バッチサイズ | 10イベント | ✗ |
| イベントサイズ | 256 KB | ✗ |
| ルール数/イベントバス | 300 | ✓ |
| ターゲット数/ルール | 5 | ✗ |
| 同時実行 (Lambda) | 1000 | ✓ |

### 5.2 最適化

**バッチ処理:**
```javascript
// ✅ 良い例: バッチ送信
const entries = orders.map(order => ({
  Source: 'orders',
  DetailType: 'OrderPlaced',
  Detail: JSON.stringify(order)
}));

// 10イベントずつバッチ処理
for (let i = 0; i < entries.length; i += 10) {
  await eventBridge.putEvents({
    Entries: entries.slice(i, i + 10)
  }).promise();
}
```

**並列処理:**
```javascript
// Lambda関数でのバッチ処理
exports.handler = async (event) => {
  const records = event.Records; // SQSからのバッチ

  await Promise.all(
    records.map(record => processOrder(record))
  );
};
```

## 次のステップ

次は [各機能詳細](./04-detailed-features.md) で各機能の詳しい使い方を学習してください。
