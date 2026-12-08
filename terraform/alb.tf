# internet-facing ALB の DNS 名を公開 URL として使う。
resource "aws_lb" "stg" {
  name               = var.name_prefix
  load_balancer_type = "application"
  internal           = false
  security_groups    = [aws_security_group.alb.id]
  subnets            = [for subnet in aws_subnet.public : subnet.id]
}

# ALB がリクエストを渡す ECS タスクの集合。
resource "aws_lb_target_group" "app" {
  name        = var.name_prefix
  port        = 8000
  protocol    = "HTTP"
  target_type = "ip" # Fargate の awsvpc ネットワークには ip を使う。
  vpc_id      = data.aws_vpc.existing.id

  health_check {
    # /health が成功したタスクにだけ通常の通信を送る。
    path                = "/health"
    healthy_threshold   = 2
    unhealthy_threshold = 2
    interval            = 30
  }
}

# HTTPS 証明書が未準備のため、プロトタイプでは HTTP 80 番で受ける。
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.stg.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    # 受けた通信を FastAPI のターゲットグループへ転送する。
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}
