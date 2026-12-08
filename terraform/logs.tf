# ECS コンテナの標準出力・エラー出力を保存する。
resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/${var.name_prefix}"
  retention_in_days = 14 # 検証環境のログを無期限に残さない。
}
