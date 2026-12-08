#!/usr/bin/env bash
# 使い方: ./scripts/deploy_stg.sh <Dependabot の PR 番号>
# Amazon Linux の既存 EC2 上で実行する。AWS 認証は EC2 の IAM ロールを使う。
set -euo pipefail

REGION="ap-northeast-1"
REPO="JunShimizu-0911/test-dependabot"
NAME="maintenance-deploy-stg"
PR_NUMBER="${1:-}"

if [[ ! "$PR_NUMBER" =~ ^[0-9]+$ ]]; then
  echo "使い方: $0 <PR 番号>" >&2
  exit 2
fi

# 秘密鍵は EC2 上の保護されたファイルに置く。リポジトリに保存しない。
: "${GITHUB_APP_ID:?GITHUB_APP_ID を設定してください}"
: "${GITHUB_INSTALLATION_ID:?GITHUB_INSTALLATION_ID を設定してください}"
: "${GITHUB_APP_PRIVATE_KEY_FILE:?GITHUB_APP_PRIVATE_KEY_FILE を設定してください}"
for command in aws docker git curl jq openssl base64; do
  command -v "$command" >/dev/null || { echo "$command が必要です" >&2; exit 1; }
done
[[ -f "$GITHUB_APP_PRIVATE_KEY_FILE" ]] || { echo "GitHub App の秘密鍵がありません" >&2; exit 1; }

# GitHub App の JWT を作り、短時間だけ有効な installation token と交換する。
# JWT は API 認証専用で、ログには出さない。
now="$(date +%s)"
header="$(printf '{"alg":"RS256","typ":"JWT"}' | openssl base64 -A | tr '+/' '-_' | tr -d '=')"
payload="$(printf '{"iat":%s,"exp":%s,"iss":"%s"}' "$((now - 60))" "$((now + 540))" "$GITHUB_APP_ID" | openssl base64 -A | tr '+/' '-_' | tr -d '=')"
unsigned="${header}.${payload}"
signature="$(printf '%s' "$unsigned" | openssl dgst -sha256 -sign "$GITHUB_APP_PRIVATE_KEY_FILE" -binary | openssl base64 -A | tr '+/' '-_' | tr -d '=')"
jwt="${unsigned}.${signature}"
token="$(curl --fail --silent --show-error -X POST \
  -H "Authorization: Bearer $jwt" -H 'Accept: application/vnd.github+json' \
  "https://api.github.com/app/installations/${GITHUB_INSTALLATION_ID}/access_tokens" | jq -r '.token')"
[[ -n "$token" && "$token" != "null" ]] || { echo "GitHub App token を取得できません" >&2; exit 1; }
unset jwt signature unsigned

# PR の作成者・状態・向き先を検査してからソースを扱う。
pr="$(curl --fail --silent --show-error \
  -H "Authorization: Bearer $token" -H 'Accept: application/vnd.github+json' \
  "https://api.github.com/repos/${REPO}/pulls/${PR_NUMBER}")"
author="$(jq -r '.user.login' <<<"$pr")"
state="$(jq -r '.state' <<<"$pr")"
base="$(jq -r '.base.ref' <<<"$pr")"
head_repo="$(jq -r '.head.repo.full_name' <<<"$pr")"
sha="$(jq -r '.head.sha' <<<"$pr")"
if [[ "$author" != "dependabot[bot]" || "$state" != "open" || "$base" != "main" || "$head_repo" != "$REPO" || ! "$sha" =~ ^[a-f0-9]{40}$ ]]; then
  echo "対象外の PR です。作成者・状態・base・head を確認してください。" >&2
  exit 1
fi
echo "PR #${PR_NUMBER} のコミット ${sha} をデプロイします"

# Docker build に渡す内容を、検証した PR のコミットに固定する。
workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT
# Docker Desktop/WSL の credential helper が失敗する環境でも動かせるよう、
# この実行だけの Docker 設定を使う。ECR token は終了時に workdir ごと消す。
mkdir -m 700 "$workdir/docker-config"
printf '{}\n' > "$workdir/docker-config/config.json"
export DOCKER_CONFIG="$workdir/docker-config"
# GitHub App token を URL や Git の設定ファイルに埋め込まない。
# GIT_ASKPASS で HTTPS 認証時だけ渡す。非公開リポジトリでも動く。
cat > "$workdir/askpass.sh" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  *Username*) printf 'x-access-token' ;;
  *) printf '%s' "$GITHUB_INSTALLATION_TOKEN" ;;
esac
EOF
chmod 700 "$workdir/askpass.sh"
export GITHUB_INSTALLATION_TOKEN="$token"
export GIT_ASKPASS="$workdir/askpass.sh" GIT_TERMINAL_PROMPT=0
git clone --quiet "https://github.com/${REPO}.git" "$workdir/repo"
git -C "$workdir/repo" fetch --quiet origin "$sha"
git -C "$workdir/repo" checkout --quiet --detach "$sha"
[[ "$(git -C "$workdir/repo" rev-parse HEAD)" == "$sha" ]] || exit 1
unset GITHUB_INSTALLATION_TOKEN token GIT_ASKPASS

# PR に含まれるテストを先に実行する。失敗したら ECR/ECS には触れない。
docker run --rm -v "$workdir/repo:/work" -w /work python:3.12-slim \
  sh -c 'pip install --quiet -r requirements-dev.txt && python -m pytest -q'

account_id="$(aws sts get-caller-identity --query Account --output text)"
registry="${account_id}.dkr.ecr.${REGION}.amazonaws.com"
image="${registry}/${NAME}:${sha}"
aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "$registry" >/dev/null

# ローカルテストはビルドしたコンテナの HTTP 応答を確認する。
docker build --platform linux/amd64 -t "$image" "$workdir/repo"
container_id="$(docker run -d -p 127.0.0.1::8000 "$image")"
trap 'docker rm -f "$container_id" >/dev/null 2>&1 || true; rm -rf "$workdir"' EXIT
host_port="$(docker port "$container_id" 8000/tcp | sed 's/.*://')"
healthy=false
for _ in {1..20}; do
  if curl --fail --silent "http://127.0.0.1:${host_port}/health" | jq -e '.status == "ok"' >/dev/null; then
    healthy=true
    break
  fi
  sleep 1
done
[[ "$healthy" == true ]] || { echo "コンテナのヘルスチェックに失敗" >&2; exit 1; }
docker rm -f "$container_id" >/dev/null
trap 'rm -rf "$workdir"' EXIT

# SHA タグは immutable。同じコミットが push 済みなら再利用する。
if ! aws ecr describe-images --region "$REGION" --repository-name "$NAME" --image-ids "imageTag=$sha" >/dev/null 2>&1; then
  docker push "$image"
fi

# Terraform の bootstrap タスク定義を元に、image だけ変更して新しい revision を登録する。
current_task="$(aws ecs describe-services --region "$REGION" --cluster "$NAME" --services "$NAME" --query 'services[0].taskDefinition' --output text)"
[[ "$current_task" != "None" ]] || { echo "ECS service がありません" >&2; exit 1; }
task_json="$(aws ecs describe-task-definition --region "$REGION" --task-definition "$current_task" --query 'taskDefinition' --output json)"
new_task="$(jq --arg image "$image" '{family, taskRoleArn, executionRoleArn, networkMode, containerDefinitions, volumes, placementConstraints, requiresCompatibilities, cpu, memory, runtimePlatform} | .containerDefinitions[0].image = $image | with_entries(select(.value != null))' <<<"$task_json")"
# この revision は AWS CLI が作るため、Terraform の default_tags は自動適用されない。
new_task_arn="$(aws ecs register-task-definition --region "$REGION" --cli-input-json "$new_task" \
  --tags 'key=Author,value=shimizu' 'key=CreatedDate,value=2026-12-08' \
         'key=Owner,value=shimizu' 'key=Project,value=maintenance-deploy' \
  --query 'taskDefinition.taskDefinitionArn' --output text)"
aws ecs update-service --region "$REGION" --cluster "$NAME" --service "$NAME" --task-definition "$new_task_arn" --desired-count 1 >/dev/null
aws ecs wait services-stable --region "$REGION" --cluster "$NAME" --services "$NAME"
echo "デプロイ完了: $image"
