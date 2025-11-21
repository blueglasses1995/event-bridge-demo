# AWS EventBridge 学習教材

このリポジトリは、AWS EventBridgeを包括的に学習するための教材とハンズオン資料を提供します。

## 📚 教材の構成

### 1. カリキュラム
- [全体像と技術原理](./docs/curriculum/01-overview.md)
- [EventBridgeの思想とユースケース](./docs/curriculum/02-philosophy.md)
- [機能一覧](./docs/curriculum/03-features.md)
- [各機能詳細](./docs/curriculum/04-detailed-features.md)

### 2. ローカル開発環境
- [開発環境セットアップガイド](./docs/setup/local-development.md)
- [Docker環境の構築](./docs/setup/docker-setup.md)

### 3. ハンズオン教材
- [基本的な使い方](./hands-on/01-basic-usage/README.md)
- [Lambda統合](./hands-on/02-lambda-integration/README.md)
- [SQS統合](./hands-on/03-sqs-integration/README.md)
- [DynamoDB統合](./hands-on/04-dynamodb-integration/README.md)
- [S3統合](./hands-on/05-s3-integration/README.md)

### 4. IaCデプロイ
- [CloudFormation](./iac/cloudformation/README.md)
- [AWS CDK](./iac/cdk/README.md)
- [Terraform](./iac/terraform/README.md)

## 🚀 クイックスタート

```bash
# リポジトリのクローン
git clone <repository-url>
cd event-bridge-demo

# ローカル開発環境の起動
docker-compose up -d

# サンプルの実行
cd hands-on/01-basic-usage
npm install
npm run demo
```

## 📖 学習の進め方

1. **理論編**: まず `docs/curriculum` のドキュメントを順番に読んでEventBridgeの概念を理解します
2. **環境構築**: `docs/setup` を参照してローカル開発環境を構築します
3. **ハンズオン**: `hands-on` ディレクトリの各教材を順番に実施します
4. **デプロイ**: `iac` ディレクトリでIaCを使った実際のデプロイを学習します

## 🛠️ 必要な環境

- Docker & Docker Compose
- Node.js 18+
- AWS CLI v2
- AWS Account (実際のAWSリソースにデプロイする場合)

## 📝 ライセンス

MIT License
