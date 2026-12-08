# クラスターは ECS サービスをまとめる名前付きの入れ物。
resource "aws_ecs_cluster" "stg" {
  name = var.name_prefix
}

# タスク定義は「どのコンテナを、どの CPU/メモリで起動するか」を表す。
# Fargate は awsvpc を使い、タスクごとにネットワークインターフェースを持つ。
resource "aws_ecs_task_definition" "app" {
  family                   = var.name_prefix
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 256
  memory                   = 512
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.ecs_task.arn

  # 最初の apply 時は desired_count=0 なので、このタグはまだ ECR に無くてもよい。
  # 初回イメージは deploy_stg.sh が push し、タスク定義の revision を作り直す。
  container_definitions = jsonencode([{
    name      = "app"
    image     = "${aws_ecr_repository.app.repository_url}:bootstrap"
    essential = true
    portMappings = [{
      containerPort = 8000
      hostPort      = 8000
      protocol      = "tcp"
    }]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.app.name
        awslogs-region        = "ap-northeast-1"
        awslogs-stream-prefix = "app"
      }
    }
  }])
}

# サービスはタスク数を維持し、ALB のターゲットグループへ登録する。
resource "aws_ecs_service" "stg" {
  name            = var.name_prefix
  cluster         = aws_ecs_cluster.stg.id
  task_definition = aws_ecs_task_definition.app.arn
  desired_count   = 0 # 初回デプロイ前はイメージがないため起動しない。
  launch_type     = "FARGATE"
  # サービスの共通タグを、実際に起動する Fargate タスクにも引き継ぐ。
  propagate_tags = "SERVICE"

  network_configuration {
    subnets          = [for subnet in aws_subnet.public : subnet.id]
    security_groups  = [aws_security_group.ecs.id]
    assign_public_ip = true # NAT を作らず ECR と CloudWatch に接続する。
  }

  load_balancer {
    # コンテナの 8000 番ポートを ALB のターゲットにする。
    target_group_arn = aws_lb_target_group.app.arn
    container_name   = "app"
    container_port   = 8000
  }

  # イメージと稼働数は手動デプロイスクリプトが更新する。
  # 以後の terraform apply で bootstrap イメージや 0 タスクに戻さない。
  lifecycle {
    ignore_changes = [task_definition, desired_count]
  }

  # リスナーと実行ロールが利用可能になってからサービスを作る。
  depends_on = [aws_lb_listener.http, aws_iam_role_policy_attachment.ecs_execution]
}
