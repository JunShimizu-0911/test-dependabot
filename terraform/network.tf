# 既存 VPC と IGW は参照のみ。Terraform に所有させない。
data "aws_vpc" "existing" {
  id = var.vpc_id
}

data "aws_internet_gateway" "existing" {
  internet_gateway_id = var.internet_gateway_id
}

# ALB は異なる AZ のサブネットを 2 つ必要とするため、1a と 1c に作る。
# for_each のキーが AZ、値が CIDR。割り当ては variables.tf で変更できる。
resource "aws_subnet" "public" {
  for_each                = var.subnet_cidrs
  vpc_id                  = data.aws_vpc.existing.id
  availability_zone       = each.key
  cidr_block              = each.value
  map_public_ip_on_launch = true
  tags                    = { Name = "${var.name_prefix}-${each.key}" }
}

resource "aws_route_table" "public" {
  vpc_id = data.aws_vpc.existing.id
  tags   = { Name = "${var.name_prefix}-public" }
}

# 0.0.0.0/0 を既存 IGW に向けることで、サブネットからインターネットへ出られる。
# IGW 自体は既存のものを使い、新規作成しない。
resource "aws_route" "internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = data.aws_internet_gateway.existing.id
}

# 作ったサブネットに上のルートテーブルを明示的に関連付ける。
resource "aws_route_table_association" "public" {
  for_each       = aws_subnet.public
  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

# セキュリティグループは ALB 用と ECS 用を分け、入口を個別に制御する。
resource "aws_security_group" "alb" {
  name_prefix = "${var.name_prefix}-alb-"
  description = "HTTP from the Internet"
  vpc_id      = data.aws_vpc.existing.id
  tags        = { Name = "${var.name_prefix}-alb" }
}

# 証明書を用意するまでの暫定設定。外部からの HTTP だけを ALB で受ける。
resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
  description       = "Prototype HTTP endpoint"
}

# ALB からターゲット（ECS）への送信を許可する。
resource "aws_vpc_security_group_egress_rule" "alb_all" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# ECS タスクにはインターネットから直接アクセスさせない。
resource "aws_security_group" "ecs" {
  name_prefix = "${var.name_prefix}-ecs-"
  description = "Only traffic from the ALB"
  vpc_id      = data.aws_vpc.existing.id
  tags        = { Name = "${var.name_prefix}-ecs" }
}

# IP アドレスではなく ALB のセキュリティグループを送信元として指定する。
# ALB の IP が変わってもルールを更新する必要がない。
resource "aws_vpc_security_group_ingress_rule" "ecs_from_alb" {
  security_group_id            = aws_security_group.ecs.id
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = 8000
  to_port                      = 8000
  ip_protocol                  = "tcp"
  description                  = "FastAPI from ALB only"
}

# ECS が ECR からの pull や CloudWatch Logs への送信に使う。
resource "aws_vpc_security_group_egress_rule" "ecs_all" {
  security_group_id = aws_security_group.ecs.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
