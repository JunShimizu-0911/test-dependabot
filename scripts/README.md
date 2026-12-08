# EC2 からの手動デプロイ

1. Terraform を適用し、EC2 に IAM instance profile が付いたことを確認します。
2. GitHub App に対象リポジトリの **Pull requests: Read** と **Contents: Read** 権限を付け、リポジトリへインストールします。
3. App の秘密鍵を EC2 の権限を絞ったファイルに置きます。Git に追加しないでください。
4. EC2 で `GITHUB_APP_ID`、`GITHUB_INSTALLATION_ID`、`GITHUB_APP_PRIVATE_KEY_FILE` を環境変数に設定します。
5. `./scripts/deploy_stg.sh <PR番号>` を実行します。`curl`、`jq`、`openssl`、`git`、`docker`、`aws` が必要です。

スクリプトは PR の作成者が `dependabot[bot]`、状態が open、base が main、head が同じリポジトリであることを確認します。コミット SHA を指定して取得し、コンテナの `/health` を確認してから ECR と ECS を更新します。

Docker の認証情報は実行ごとに一時ディレクトリへ保存し、終了時に削除します。WSL の Docker credential helper が失敗する環境でも、通常の Docker 設定ファイルは変更しません。

GitHub App のトークンと秘密鍵は表示・保存しません。EC2 の Docker と AWS CLI は導入済みという前提です。実行用ユーザーに Docker を使う権限が必要です。
