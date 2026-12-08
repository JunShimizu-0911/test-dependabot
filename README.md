# Dependabot → Fargate 検証用プロトタイプ

FastAPI が `{"message":"Hello, World!"}` を返す最小アプリです。Dependabot の PR を既存 Amazon Linux EC2 から手動で取得し、stg の ECS Fargate へ反映します。東京リージョン専用です。

> **検証専用:** 初期の FastAPI 0.156.0 は、Dependabot のセキュリティ更新を試すため意図的に脆弱な版です。ALB は暫定的に HTTP で公開します。検証後は修正版へ更新し、HTTPS 化してください。

## ディレクトリ

- `app/`: FastAPI アプリ
- `tests/`: HTTP 応答のテスト
- `requirements.in`: アプリで直接使う依存関係
- `requirements.txt`: `pip-compile` が生成する固定版
- `terraform/`: stg の AWS リソース
- `scripts/deploy_stg.sh`: EC2 からの手動デプロイ

## 依存関係の更新

Python 3.12 と `pip-tools==7.5.2` を使います。

```bash
python3 -m pip install 'pip-tools==7.5.2'
pip-compile --output-file=requirements.txt requirements.in
pip-compile --output-file=requirements-dev.txt requirements-dev.in
python3 -m pip install -r requirements-dev.txt
python3 -m pytest
```

Dependabot は `.github/dependabot.yml` に従って月曜日に pip の更新を確認します。通常のバージョン更新は、公開後 1 日以上のマイナー/パッチ版を 1 件の PR にまとめ、メジャー更新を除外します。PR の `requirements.in` と `requirements.txt` が食い違う場合は `pip-compile` を再実行します。

**GitHub の制約:** `cooldown` と週次スケジュールはセキュリティ更新 PR には適用されません。GitHub リポジトリで **Dependabot security updates** を有効にすると、脆弱性修正 PR は公開後 1 日未満でも作られる場合があります。この更新条件をすべての PR に厳密に適用する運用では、**Dependabot alerts** は有効にし、**Dependabot security updates** は無効にして、週次の通常更新 PR を使ってください。初回の FastAPI 更新 PR が作られるか、GitHub 上で確認します。

## Terraform の適用

`terraform/` で作業します。既存 VPC `vpc-07cfbd669e5038dcd` と IGW `igw-038775c13b5c45ad9` を参照し、1a と 1c にそれぞれ `/26` の新規パブリックサブネットを作ります。`terraform plan` で CIDR の重複と既存リソースへの影響を確認してください。

```bash
cd terraform
terraform init
terraform fmt -check
terraform validate
terraform plan
terraform apply
terraform output
```

Terraform state はローカルに作られます。複数人で運用する際は S3 などの共有 backend を設定してください。初回 apply では ECS サービスの稼働タスク数は 0 です。

Terraform はデプロイ用の IAM role と instance profile を作ります。既存 EC2 `i-05d3e0bcda731bf4a` に profile が**付いていないこと**を確認し、次のコマンドで一度だけ関連付けます。既に profile がある場合は置き換えず、その role にデプロイ権限を追加する設計に変更してください。

```bash
aws ec2 describe-iam-instance-profile-associations --region ap-northeast-1 \
  --filters Name=instance-id,Values=i-05d3e0bcda731bf4a
aws ec2 associate-iam-instance-profile --region ap-northeast-1 \
  --instance-id i-05d3e0bcda731bf4a \
  --iam-instance-profile Name=maintenance-deploy-stg-deploy
```

## PR を stg にデプロイ

GitHub App を対象リポジトリにインストールし、App ID、Installation ID、秘密鍵のパスを EC2 に設定します。詳細は [scripts/README.md](scripts/README.md) を参照してください。

```bash
export GITHUB_APP_ID='<App ID>'
export GITHUB_INSTALLATION_ID='<Installation ID>'
export GITHUB_APP_PRIVATE_KEY_FILE='/保護されたパス/app.pem'
./scripts/deploy_stg.sh <DependabotのPR番号>
```

スクリプトは PR の作成者と状態を確認し、コミット SHA を固定して取得します。コンテナをビルドして `/health` を確認した後、ECR に push して ECS サービスを 1 タスクに更新します。`terraform output alb_url` の URL で応答を確認できます。

EventBridge Scheduler による定期起動、prod デプロイ、メール通知は今回の範囲に含めていません。
