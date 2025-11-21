# IaC (Infrastructure as Code) でのデプロイ

このディレクトリには、EventBridgeとそれに関連するリソースをIaCでデプロイするための教材が含まれています。

## 提供しているIaCツール

1. **CloudFormation** - AWSネイティブのIaCツール
2. **AWS CDK** - TypeScript/Pythonなどでインフラを定義
3. **Terraform** - マルチクラウド対応のIaCツール

## 各ツールの比較

| 特徴 | CloudFormation | AWS CDK | Terraform |
|------|---------------|---------|-----------|
| 言語 | JSON/YAML | TypeScript, Python等 | HCL |
| AWS統合 | ネイティブ | ネイティブ | プロバイダー経由 |
| 学習曲線 | 中 | 低（プログラミング言語使用） | 中 |
| 状態管理 | AWSが管理 | CloudFormationベース | ローカル/リモート |
| マルチクラウド | ✗ | ✗ | ✓ |
| コミュニティ | 大 | 成長中 | 大 |

## クイックスタート

### CloudFormation

```bash
cd iac/cloudformation
aws cloudformation deploy \
  --template-file eventbridge-stack.yaml \
  --stack-name eventbridge-demo \
  --capabilities CAPABILITY_IAM
```

### AWS CDK

```bash
cd iac/cdk
npm install
cdk bootstrap
cdk deploy
```

### Terraform

```bash
cd iac/terraform
terraform init
terraform plan
terraform apply
```

## リソース構成

各IaCツールで以下のリソースをデプロイします:

- **EventBridge Event Bus** (カスタムイベントバス)
- **EventBridge Rules** (イベントルール)
- **Lambda Functions** (イベントプロセッサ)
- **SQS Queues** (標準キュー、FIFOキュー、DLQ)
- **DynamoDB Tables** (イベントストア)
- **S3 Buckets** (アーカイブ用)
- **IAM Roles** (権限設定)

## ベストプラクティス

1. **環境ごとの分離**
   - dev, staging, production環境を分離
   - パラメータやタグで環境を識別

2. **モジュール化**
   - 再利用可能なコンポーネントを作成
   - DRY原則を適用

3. **バージョン管理**
   - IaCコードをGitで管理
   - 変更履歴を追跡

4. **セキュリティ**
   - 最小権限の原則
   - シークレットはAWS Secrets Managerを使用

5. **テスト**
   - デプロイ前にバリデーション
   - 自動テストの実装

## 次のステップ

各IaCツールの詳細については、それぞれのディレクトリのREADMEを参照してください:

- [CloudFormation](./cloudformation/README.md)
- [AWS CDK](./cdk/README.md)
- [Terraform](./terraform/README.md)
