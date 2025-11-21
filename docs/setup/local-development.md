# ローカル開発環境セットアップガイド

## 1. 概要

このガイドでは、AWS EventBridgeをローカルで開発・テストするための環境構築方法を説明します。

### 使用するツール

- **LocalStack**: AWSサービスをローカルでエミュレート
- **Docker & Docker Compose**: コンテナ環境
- **AWS CLI**: AWSコマンドラインツール
- **Node.js**: サンプルコードの実行
- **aws-sam-cli**: Lambda関数のローカルテスト

## 2. 前提条件

### 必須ソフトウェア

```bash
# Docker & Docker Compose
docker --version  # 20.10.0以上
docker-compose --version  # 1.29.0以上

# Node.js & npm
node --version  # 18.0.0以上
npm --version   # 9.0.0以上

# AWS CLI
aws --version  # 2.0.0以上
```

### インストール手順

#### macOS

```bash
# Homebrew経由でインストール
brew install docker
brew install docker-compose
brew install node
brew install awscli

# Docker Desktopのインストールも推奨
```

#### Ubuntu/Debian

```bash
# Docker
curl -fsSL https://get.docker.com -o get-docker.sh
sudo sh get-docker.sh
sudo usermod -aG docker $USER

# Docker Compose
sudo curl -L "https://github.com/docker/compose/releases/latest/download/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose
sudo chmod +x /usr/local/bin/docker-compose

# Node.js (nvm経由)
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.0/install.sh | bash
nvm install 18
nvm use 18

# AWS CLI
curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
unzip awscliv2.zip
sudo ./aws/install
```

#### Windows

```powershell
# Chocolatey経由でインストール
choco install docker-desktop
choco install nodejs
choco install awscli

# または、各公式サイトからインストーラーをダウンロード
```

## 3. LocalStackのセットアップ

### 3.1 Docker Composeファイル

プロジェクトルートに `docker-compose.yml` を作成:

```yaml
version: '3.8'

services:
  localstack:
    image: localstack/localstack:latest
    container_name: eventbridge-localstack
    ports:
      - "4566:4566"  # LocalStack Gateway
      - "4571:4571"  # LocalStack Dashboard
    environment:
      - SERVICES=events,lambda,sqs,dynamodb,s3,logs
      - DEBUG=1
      - DATA_DIR=/tmp/localstack/data
      - LAMBDA_EXECUTOR=docker-reuse
      - DOCKER_HOST=unix:///var/run/docker.sock
      - PERSISTENCE=1
    volumes:
      - "./localstack-data:/tmp/localstack"
      - "/var/run/docker.sock:/var/run/docker.sock"
      - "./init-scripts:/docker-entrypoint-initaws.d"
    networks:
      - eventbridge-network

  # ローカル開発用のツール
  aws-cli:
    image: amazon/aws-cli:latest
    container_name: eventbridge-aws-cli
    environment:
      - AWS_ACCESS_KEY_ID=test
      - AWS_SECRET_ACCESS_KEY=test
      - AWS_DEFAULT_REGION=us-east-1
      - AWS_ENDPOINT_URL=http://localstack:4566
    networks:
      - eventbridge-network
    depends_on:
      - localstack
    command: --version

  # DynamoDB Admin UI (オプション)
  dynamodb-admin:
    image: aaronshaf/dynamodb-admin:latest
    container_name: eventbridge-dynamodb-admin
    ports:
      - "8001:8001"
    environment:
      - DYNAMO_ENDPOINT=http://localstack:4566
      - AWS_REGION=us-east-1
    networks:
      - eventbridge-network
    depends_on:
      - localstack

networks:
  eventbridge-network:
    driver: bridge

volumes:
  localstack-data:
```

### 3.2 初期化スクリプト

`init-scripts/01-setup-resources.sh` を作成:

```bash
#!/bin/bash

echo "Initializing LocalStack resources..."

# EventBridgeのイベントバスを作成
awslocal events create-event-bus --name custom-event-bus
echo "✓ Created custom event bus"

# SQSキューを作成
awslocal sqs create-queue --queue-name eventbridge-test-queue
awslocal sqs create-queue --queue-name eventbridge-dlq
echo "✓ Created SQS queues"

# DynamoDBテーブルを作成
awslocal dynamodb create-table \
  --table-name Events \
  --attribute-definitions \
    AttributeName=eventId,AttributeType=S \
    AttributeName=timestamp,AttributeType=N \
  --key-schema \
    AttributeName=eventId,KeyType=HASH \
    AttributeName=timestamp,KeyType=RANGE \
  --billing-mode PAY_PER_REQUEST
echo "✓ Created DynamoDB table"

# S3バケットを作成
awslocal s3 mb s3://eventbridge-test-bucket
echo "✓ Created S3 bucket"

# Lambda関数用のロールを作成
awslocal iam create-role \
  --role-name lambda-execution-role \
  --assume-role-policy-document '{
    "Version": "2012-10-17",
    "Statement": [{
      "Effect": "Allow",
      "Principal": {"Service": "lambda.amazonaws.com"},
      "Action": "sts:AssumeRole"
    }]
  }'
echo "✓ Created IAM role"

echo "Initialization complete!"
```

実行権限を付与:

```bash
chmod +x init-scripts/01-setup-resources.sh
```

### 3.3 起動と確認

```bash
# LocalStackの起動
docker-compose up -d

# ログの確認
docker-compose logs -f localstack

# ヘルスチェック
curl http://localhost:4566/_localstack/health | jq
```

正常に起動すると以下のような出力が得られます:

```json
{
  "services": {
    "events": "running",
    "lambda": "running",
    "sqs": "running",
    "dynamodb": "running",
    "s3": "running",
    "logs": "running"
  }
}
```

## 4. AWS CLIの設定

### 4.1 ローカル用のプロファイル作成

`~/.aws/config` に追加:

```ini
[profile localstack]
region = us-east-1
output = json
endpoint_url = http://localhost:4566
```

`~/.aws/credentials` に追加:

```ini
[localstack]
aws_access_key_id = test
aws_secret_access_key = test
```

### 4.2 エイリアスの設定 (推奨)

`~/.bashrc` または `~/.zshrc` に追加:

```bash
# LocalStack用のエイリアス
alias awslocal="aws --endpoint-url=http://localhost:4566 --profile localstack"

# よく使うコマンドのショートカット
alias eb-list-buses="awslocal events list-event-buses"
alias eb-list-rules="awslocal events list-rules"
alias eb-put-events="awslocal events put-events"
alias sqs-receive="awslocal sqs receive-message --queue-url"
alias ddb-scan="awslocal dynamodb scan --table-name"
```

設定を反映:

```bash
source ~/.bashrc  # または source ~/.zshrc
```

### 4.3 動作確認

```bash
# イベントバスの一覧を取得
awslocal events list-event-buses

# SQSキューの一覧を取得
awslocal sqs list-queues

# DynamoDBテーブルの一覧を取得
awslocal dynamodb list-tables

# S3バケットの一覧を取得
awslocal s3 ls
```

## 5. Node.jsプロジェクトのセットアップ

### 5.1 プロジェクトの初期化

```bash
# プロジェクトディレクトリの作成
mkdir eventbridge-local-dev
cd eventbridge-local-dev

# package.jsonの作成
npm init -y

# 必要なパッケージのインストール
npm install @aws-sdk/client-eventbridge
npm install @aws-sdk/client-sqs
npm install @aws-sdk/client-dynamodb
npm install @aws-sdk/client-s3
npm install @aws-sdk/client-lambda
npm install dotenv

# 開発用パッケージ
npm install --save-dev jest @types/jest ts-jest typescript @types/node
npm install --save-dev nodemon
```

### 5.2 TypeScript設定

`tsconfig.json`:

```json
{
  "compilerOptions": {
    "target": "ES2020",
    "module": "commonjs",
    "lib": ["ES2020"],
    "outDir": "./dist",
    "rootDir": "./src",
    "strict": true,
    "esModuleInterop": true,
    "skipLibCheck": true,
    "forceConsistentCasingInFileNames": true,
    "resolveJsonModule": true,
    "moduleResolution": "node"
  },
  "include": ["src/**/*"],
  "exclude": ["node_modules", "dist"]
}
```

### 5.3 環境変数設定

`.env`:

```env
# LocalStack設定
AWS_ENDPOINT_URL=http://localhost:4566
AWS_REGION=us-east-1
AWS_ACCESS_KEY_ID=test
AWS_SECRET_ACCESS_KEY=test

# EventBridge設定
EVENT_BUS_NAME=custom-event-bus

# その他のリソース
SQS_QUEUE_URL=http://localhost:4566/000000000000/eventbridge-test-queue
DYNAMODB_TABLE_NAME=Events
S3_BUCKET_NAME=eventbridge-test-bucket
```

### 5.4 ユーティリティクラス

`src/utils/aws-clients.ts`:

```typescript
import { EventBridgeClient } from '@aws-sdk/client-eventbridge';
import { SQSClient } from '@aws-sdk/client-sqs';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { S3Client } from '@aws-sdk/client-s3';
import { LambdaClient } from '@aws-sdk/client-lambda';
import dotenv from 'dotenv';

dotenv.config();

const isLocal = process.env.AWS_ENDPOINT_URL !== undefined;

const clientConfig = {
  region: process.env.AWS_REGION || 'us-east-1',
  ...(isLocal && {
    endpoint: process.env.AWS_ENDPOINT_URL,
    credentials: {
      accessKeyId: process.env.AWS_ACCESS_KEY_ID || 'test',
      secretAccessKey: process.env.AWS_SECRET_ACCESS_KEY || 'test',
    },
  }),
};

export const eventBridgeClient = new EventBridgeClient(clientConfig);
export const sqsClient = new SQSClient(clientConfig);
export const dynamoDBClient = new DynamoDBClient(clientConfig);
export const s3Client = new S3Client(clientConfig);
export const lambdaClient = new LambdaClient(clientConfig);
```

### 5.5 package.json スクリプト

```json
{
  "scripts": {
    "build": "tsc",
    "dev": "nodemon --exec ts-node src/index.ts",
    "test": "jest",
    "test:watch": "jest --watch",
    "localstack:start": "docker-compose up -d",
    "localstack:stop": "docker-compose down",
    "localstack:logs": "docker-compose logs -f localstack"
  }
}
```

## 6. テストヘルパーの作成

### 6.1 EventBridgeテストヘルパー

`src/test-helpers/eventbridge-helper.ts`:

```typescript
import {
  PutEventsCommand,
  ListRulesCommand,
  DescribeRuleCommand,
} from '@aws-sdk/client-eventbridge';
import { eventBridgeClient } from '../utils/aws-clients';

export class EventBridgeTestHelper {
  async putEvent(detail: any, detailType: string, source: string) {
    const command = new PutEventsCommand({
      Entries: [
        {
          Source: source,
          DetailType: detailType,
          Detail: JSON.stringify(detail),
          EventBusName: process.env.EVENT_BUS_NAME,
        },
      ],
    });

    const response = await eventBridgeClient.send(command);
    console.log('Event sent:', response);
    return response;
  }

  async listRules(eventBusName?: string) {
    const command = new ListRulesCommand({
      EventBusName: eventBusName,
    });

    return await eventBridgeClient.send(command);
  }

  async waitForEventDelivery(delayMs: number = 2000) {
    return new Promise((resolve) => setTimeout(resolve, delayMs));
  }
}
```

### 6.2 SQSテストヘルパー

`src/test-helpers/sqs-helper.ts`:

```typescript
import {
  ReceiveMessageCommand,
  DeleteMessageCommand,
  PurgeQueueCommand,
} from '@aws-sdk/client-sqs';
import { sqsClient } from '../utils/aws-clients';

export class SQSTestHelper {
  constructor(private queueUrl: string) {}

  async receiveMessages(maxMessages: number = 10, waitTimeSeconds: number = 5) {
    const command = new ReceiveMessageCommand({
      QueueUrl: this.queueUrl,
      MaxNumberOfMessages: maxMessages,
      WaitTimeSeconds: waitTimeSeconds,
    });

    const response = await sqsClient.send(command);
    return response.Messages || [];
  }

  async deleteMessage(receiptHandle: string) {
    const command = new DeleteMessageCommand({
      QueueUrl: this.queueUrl,
      ReceiptHandle: receiptHandle,
    });

    await sqsClient.send(command);
  }

  async purgeQueue() {
    const command = new PurgeQueueCommand({
      QueueUrl: this.queueUrl,
    });

    await sqsClient.send(command);
  }
}
```

## 7. デバッグとトラブルシューティング

### 7.1 LocalStackのログ確認

```bash
# リアルタイムログ
docker-compose logs -f localstack

# 特定のサービスのログをフィルタ
docker-compose logs localstack | grep "events"
```

### 7.2 LocalStackのリセット

```bash
# コンテナの停止と削除
docker-compose down

# ボリュームも削除してクリーンな状態に
docker-compose down -v
rm -rf localstack-data

# 再起動
docker-compose up -d
```

### 7.3 接続テスト

`src/test-connection.ts`:

```typescript
import { eventBridgeClient } from './utils/aws-clients';
import { ListEventBusesCommand } from '@aws-sdk/client-eventbridge';

async function testConnection() {
  try {
    const command = new ListEventBusesCommand({});
    const response = await eventBridgeClient.send(command);

    console.log('✓ Successfully connected to EventBridge');
    console.log('Event buses:', response.EventBuses?.map(b => b.Name));
  } catch (error) {
    console.error('✗ Failed to connect:', error);
  }
}

testConnection();
```

実行:

```bash
npx ts-node src/test-connection.ts
```

### 7.4 よくある問題と解決策

#### 問題: LocalStackに接続できない

```bash
# LocalStackのステータス確認
docker-compose ps

# ポートが使用されているか確認
lsof -i :4566

# LocalStackの再起動
docker-compose restart localstack
```

#### 問題: イベントが配信されない

```bash
# ルールの確認
awslocal events list-rules

# ターゲットの確認
awslocal events list-targets-by-rule --rule <rule-name>

# CloudWatch Logsの確認 (LocalStackでは限定的)
awslocal logs tail /aws/events/<rule-name> --follow
```

#### 問題: Lambda関数が実行されない

```bash
# Lambda関数のログを確認
docker-compose logs -f localstack | grep lambda

# Docker-in-Dockerの権限確認
docker exec -it eventbridge-localstack ls -la /var/run/docker.sock
```

## 8. 開発ワークフロー

### 8.1 日常的な開発サイクル

```bash
# 1. LocalStackを起動
docker-compose up -d

# 2. コードを編集
# ... src/index.ts などを編集 ...

# 3. 開発モードで実行
npm run dev

# 4. テストを実行
npm test

# 5. 終了時にLocalStackを停止
docker-compose down
```

### 8.2 CI/CD統合

`.github/workflows/test.yml`:

```yaml
name: Test with LocalStack

on: [push, pull_request]

jobs:
  test:
    runs-on: ubuntu-latest

    steps:
      - uses: actions/checkout@v3

      - name: Setup Node.js
        uses: actions/setup-node@v3
        with:
          node-version: '18'

      - name: Install dependencies
        run: npm ci

      - name: Start LocalStack
        run: docker-compose up -d

      - name: Wait for LocalStack
        run: |
          timeout 60 bash -c 'until curl -s http://localhost:4566/_localstack/health | grep -q "running"; do sleep 1; done'

      - name: Run tests
        run: npm test

      - name: Stop LocalStack
        run: docker-compose down
```

## 次のステップ

環境構築が完了したら、以下のハンズオンに進んでください:

1. [基本的な使い方](../../hands-on/01-basic-usage/README.md)
2. [Lambda統合](../../hands-on/02-lambda-integration/README.md)
3. [SQS統合](../../hands-on/03-sqs-integration/README.md)
