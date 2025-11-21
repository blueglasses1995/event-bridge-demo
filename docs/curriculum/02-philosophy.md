# EventBridgeの思想とユースケース

## 1. EventBridgeの設計思想

### 1.1 イベントファースト思考

EventBridgeは「イベントファースト」の考え方に基づいています:

```
従来のアプローチ:
┌─────────┐  直接呼び出し  ┌─────────┐
│ Service │ ───────────> │ Service │
│    A    │ <─────────── │    B    │
└─────────┘   同期応答    └─────────┘
問題: 密結合、スケールしにくい、障害の連鎖

イベント駆動アプローチ:
┌─────────┐              ┌─────────┐
│ Service │──┐        ┌─>│ Service │
│    A    │  │  Event │  │    B    │
└─────────┘  ▼  Bus   │  └─────────┘
         ┌──────────┐ │
         │EventBridge│─┤
         └──────────┘ │  ┌─────────┐
                      └─>│ Service │
                         │    C    │
                         └─────────┘
利点: 疎結合、スケーラブル、障害分離
```

### 1.2 "Tell, Don't Ask" 原則

EventBridgeは「尋ねるな、伝えよ」の原則を体現しています:

```javascript
// ❌ 悪い例: 尋ねるスタイル
if (orderService.getOrderStatus(orderId) === 'completed') {
  inventoryService.updateInventory(orderId);
  emailService.sendConfirmation(orderId);
}

// ✅ 良い例: 伝えるスタイル
eventBridge.putEvents({
  DetailType: 'OrderCompleted',
  Detail: { orderId, items, total }
});
// 各サービスが自分で判断して反応する
```

### 1.3 単一責任の原則

各イベントとルールは単一の責任を持つべきです:

```json
// ✅ 良い例: 明確な単一の責任
{
  "detail-type": "Order Placed",
  "source": "order.service",
  "detail": {
    "orderId": "12345",
    "customerId": "67890",
    "items": [...],
    "total": 99.99
  }
}

// ❌ 悪い例: 複数の責任が混在
{
  "detail-type": "Order And Inventory And Email",
  "detail": {
    "doInventoryUpdate": true,
    "sendEmail": true,
    "updateAnalytics": true
  }
}
```

## 2. コアコンセプト

### 2.1 Publishers and Subscribers パターン

EventBridgeはPub/Subパターンの実装です:

```
┌──────────────┐
│  Publisher   │ 「何が起きたか」を知っている
│  (発行者)    │ 「誰が関心を持つか」を知らない
└───────┬──────┘
        │
        ▼
┌──────────────┐
│ Event Bus    │ ルーティングを担当
└───────┬──────┘
        │
        ├────────────┬────────────┐
        ▼            ▼            ▼
┌──────────┐  ┌──────────┐  ┌──────────┐
│Subscriber│  │Subscriber│  │Subscriber│
│    A     │  │    B     │  │    C     │
└──────────┘  └──────────┘  └──────────┘
各サブスクライバーは:
- 自分が関心のあるイベントを選択
- 独立して処理を実行
- 他のサブスクライバーを知らない
```

### 2.2 Content-Based Routing

EventBridgeはイベントの内容に基づいてルーティングします:

```json
{
  "source": ["order.service"],
  "detail-type": ["Order Placed"],
  "detail": {
    "total": [{"numeric": [">", 1000]}],
    "priority": ["high"]
  }
}
```

このパターンにより:
- 動的なルーティングが可能
- ビジネスロジックをルール層に分離
- コードを変更せずに新しいワークフローを追加

### 2.3 Choreography over Orchestration

EventBridgeは「オーケストレーション」より「コレオグラフィ」を推奨:

```
オーケストレーション (中央制御):
┌────────────┐
│Orchestrator│──> Service A
│            │──> Service B
│            │──> Service C
└────────────┘
問題: 中央の複雑性、SPOFのリスク

コレオグラフィ (分散制御):
Event → Service A ──> Event → Service B ──> Event → Service C
利点: 各サービスが自律的、柔軟性が高い
```

ただし、複雑なワークフローにはStep Functionsと組み合わせる:

```
EventBridge (コレオグラフィ) + Step Functions (オーケストレーション)
= ハイブリッドアプローチ
```

## 3. 主要なユースケース

### 3.1 マイクロサービス統合

**シナリオ**: Eコマースプラットフォームでの注文処理

```
┌─────────────┐
│ Order API   │ 注文を受け付け
└──────┬──────┘
       │ OrderPlaced イベント
       ▼
┌──────────────┐
│ EventBridge  │
└──┬───┬───┬───┘
   │   │   │
   │   │   └──> Payment Service (決済処理)
   │   │
   │   └──────> Inventory Service (在庫更新)
   │
   └──────────> Notification Service (通知送信)
               └──> Email, SMS, Push
```

**実装例**:

```javascript
// Order Service
await eventBridge.putEvents({
  Entries: [{
    Source: 'ecommerce.orders',
    DetailType: 'Order Placed',
    Detail: JSON.stringify({
      orderId: '12345',
      customerId: 'user-789',
      items: [{ sku: 'PROD-001', qty: 2 }],
      total: 99.99,
      timestamp: new Date().toISOString()
    })
  }]
});

// 各サービスは独立してイベントを処理
// - Payment Service: 決済を実行
// - Inventory Service: 在庫を減らす
// - Notification Service: 確認メールを送信
```

**利点**:
- 各サービスが独立してデプロイ可能
- 新しいサービス(例: ロイヤリティポイント)を追加しても既存のコードを変更不要
- 一つのサービスの障害が他に波及しない

### 3.2 リアルタイムデータ処理

**シナリオ**: IoTセンサーデータのリアルタイム分析

```
┌──────────────┐
│ IoT Devices  │ 温度、湿度、振動などのデータ
└──────┬───────┘
       │ 毎秒数千のイベント
       ▼
┌──────────────┐
│ IoT Core     │ デバイスからデータを受信
└──────┬───────┘
       │
       ▼
┌──────────────┐
│ EventBridge  │ ルールでフィルタリング
└──┬────┬──────┘
   │    │
   │    └──> DynamoDB (全データを保存)
   │
   ├───> Lambda (異常値検出)
   │     └──> SNS (アラート)
   │
   └───> Kinesis Data Firehose
         └──> S3 (長期保存)
         └──> Redshift (分析)
```

**イベントパターン例**:

```json
{
  "source": ["iot.sensors"],
  "detail-type": ["Sensor Reading"],
  "detail": {
    "temperature": [{"numeric": [">", 80]}],
    "sensorType": ["temperature"]
  }
}
```

### 3.3 アプリケーション統合

**シナリオ**: SaaSアプリケーションとの統合

```
┌─────────────┐
│  Shopify    │ 新規注文
└──────┬──────┘
       │
       ▼
┌──────────────┐
│ EventBridge  │ Shopifyパートナーイベントソース
└──┬───┬───┬───┘
   │   │   │
   │   │   └──> Salesforce (CRM更新)
   │   │
   │   └──────> Slack (通知)
   │
   └──────────> Lambda (カスタム処理)
                └──> 会計システム連携
```

**利点**:
- ノーコード/ローコードで統合
- APIキーの管理が不要
- 標準化されたイベント形式

### 3.4 イベントソーシング

**シナリオ**: 銀行口座システム

```
┌─────────────┐
│   Command   │
│ (入金/出金)  │
└──────┬──────┘
       │
       ▼
┌──────────────┐
│ EventBridge  │
└──────┬───────┘
       │
       ├──> DynamoDB (イベントストア)
       │     - AccountCreated
       │     - MoneyDeposited
       │     - MoneyWithdrawn
       │
       ├──> Lambda (残高計算)
       │     └──> DynamoDB (現在の残高)
       │
       └──> Lambda (監査ログ)
             └──> CloudWatch Logs
```

**実装パターン**:

```javascript
// イベントの発行
const events = [
  {
    DetailType: 'Account.MoneyDeposited',
    Source: 'banking.accounts',
    Detail: JSON.stringify({
      accountId: 'ACC-123',
      amount: 100.00,
      currency: 'USD',
      timestamp: new Date().toISOString(),
      transactionId: 'TXN-456'
    })
  }
];

await eventBridge.putEvents({ Entries: events });

// 残高の再構築(イベントリプレイ機能を使用)
const balance = events
  .filter(e => e.DetailType.startsWith('Account.'))
  .reduce((acc, event) => {
    const detail = JSON.parse(event.Detail);
    if (event.DetailType === 'Account.MoneyDeposited') {
      return acc + detail.amount;
    } else if (event.DetailType === 'Account.MoneyWithdrawn') {
      return acc - detail.amount;
    }
    return acc;
  }, 0);
```

### 3.5 ワークフローの自動化

**シナリオ**: CI/CDパイプライン

```
┌─────────────┐
│   GitHub    │ コードプッシュ
└──────┬──────┘
       │ Webhook → API Gateway → Lambda
       ▼
┌──────────────┐
│ EventBridge  │
└──┬───┬───┬───┘
   │   │   │
   │   │   └──> CodeBuild (ビルド開始)
   │   │         └──> BuildCompleted イベント
   │   │               ▼
   │   │         Step Functions (テスト→デプロイ)
   │   │
   │   └──────> Lambda (Slack通知)
   │
   └──────────> Lambda (Jira更新)
```

### 3.6 スケジュールタスク

**シナリオ**: 定期的なバッチ処理

```
EventBridge Schedule
  ├─> 毎日 0:00 UTC: Lambda (日次レポート生成)
  ├─> 毎時 0分: Lambda (キャッシュクリア)
  ├─> 毎週月曜 9:00: Lambda (週次集計)
  └─> Cron(0 */15 * * *): Lambda (ヘルスチェック)
```

**実装例**:

```json
{
  "ScheduleExpression": "cron(0 0 * * ? *)",
  "Target": {
    "Arn": "arn:aws:lambda:us-east-1:123456789012:function:DailyReport",
    "Input": "{\"reportType\": \"daily\", \"format\": \"pdf\"}"
  }
}
```

### 3.7 障害対応とリカバリ

**シナリオ**: システム障害の自動対応

```
┌─────────────┐
│ CloudWatch  │ メトリクスアラーム
└──────┬──────┘
       │ EC2 CPU > 80%
       ▼
┌──────────────┐
│ EventBridge  │
└──┬───┬───────┘
   │   │
   │   └──────> Lambda (Auto Scaling)
   │
   ├──────────> Lambda (PagerDuty通知)
   │
   └──────────> Step Functions (調査ワークフロー)
                 ├─> Lambda (ログ収集)
                 ├─> Lambda (スナップショット作成)
                 └─> Lambda (レポート生成)
```

### 3.8 クロスアカウント・クロスリージョン統合

**シナリオ**: マルチアカウント環境でのイベント集約

```
Account A (Dev)          Account B (Prod)        Account C (Audit)
┌──────────────┐        ┌──────────────┐        ┌──────────────┐
│ EventBridge  │───┐    │ EventBridge  │───┐    │ EventBridge  │
└──────────────┘   │    └──────────────┘   │    └──────────────┘
                   │                        │           │
                   └────────────┬───────────┘           │
                                ▼                        │
                        ┌──────────────┐                │
                        │Central Event │                │
                        │    Bus       │ <──────────────┘
                        └──────┬───────┘
                               │
                               ├──> Lambda (集約処理)
                               ├──> S3 (監査ログ)
                               └──> CloudWatch (メトリクス)
```

## 4. アンチパターン

### 4.1 ❌ 同期処理の代替として使用

```javascript
// ❌ 悪い例
await eventBridge.putEvents(...);
// ここで処理が完了するのを待つことはできない
return response; // 実際の結果がまだない
```

**解決策**: 同期処理が必要な場合はAPI Gateway + Lambdaを使用

### 4.2 ❌ 巨大なイベントペイロード

```javascript
// ❌ 悪い例: 256KB制限を超える可能性
{
  "detail": {
    "fullDocument": "...巨大なPDFのbase64...",
    "allUserData": [...]
  }
}

// ✅ 良い例: 参照を渡す
{
  "detail": {
    "documentS3Key": "documents/invoice-123.pdf",
    "userId": "user-456"
  }
}
```

### 4.3 ❌ イベントの順序依存

```javascript
// ❌ 悪い例: イベントの順序を仮定
// Event 1: UserCreated
// Event 2: UserProfileUpdated
// Event 2が先に処理される可能性がある
```

**解決策**:
- イベントに順序番号を含める
- DynamoDBでの条件付き更新を使用
- 順序が重要な場合はKinesisを検討

### 4.4 ❌ イベントバスの過度な使用

```javascript
// ❌ 悪い例: すべての通信にEventBridgeを使用
function calculateTotal(items) {
  // 単純な計算にイベントは不要
  eventBridge.putEvents(...);
}

// ✅ 良い例: 適切なツールを使用
function calculateTotal(items) {
  return items.reduce((sum, item) => sum + item.price, 0);
}

// EventBridgeは境界を越えた通信に使用
if (needsNotification) {
  eventBridge.putEvents({
    DetailType: 'Order.TotalCalculated',
    Detail: { orderId, total }
  });
}
```

## 5. ベストプラクティス

### 5.1 イベント設計のベストプラクティス

1. **イベント名は過去形を使用**
   - ✅ `OrderPlaced`, `PaymentCompleted`
   - ❌ `PlaceOrder`, `CompletePayment`

2. **イベントは不変**
   - 発行後にイベントを変更しない
   - 新しいイベントで訂正する

3. **イベントスキーマのバージョニング**
   ```json
   {
     "version": "1.0",
     "detail-type": "Order.Placed.v1"
   }
   ```

4. **豊富なイベント情報**
   - 必要な情報をすべて含める
   - 受信者がAPIを呼び出す必要を最小化

### 5.2 運用のベストプラクティス

1. **Dead Letter Queueを設定**
2. **CloudWatch Logsでイベントをログ記録**
3. **メトリクスとアラームを設定**
4. **イベントアーカイブを有効化** (重要なイベント)
5. **タグを使用してリソースを整理**

### 5.3 コストの最適化

1. **不要なイベントをフィルタリング**
2. **バッチ処理を使用** (PutEventsは最大10イベント/call)
3. **イベントサイズを最小化**
4. **スケジュールルールを統合**

## 次のステップ

次は [機能一覧](./03-features.md) を確認してください。
