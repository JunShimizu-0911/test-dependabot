# ECS タスクが IAM ロールを引き受けられるようにする信頼ポリシー。
data "aws_iam_policy_document" "ecs_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

# 実行ロール: ECS が ECR からイメージを pull し、ログを送るために使う。
resource "aws_iam_role" "ecs_execution" {
  name               = "${var.name_prefix}-execution"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
}

resource "aws_iam_role_policy_attachment" "ecs_execution" {
  role       = aws_iam_role.ecs_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# タスクロール: アプリ自身が AWS API を呼ぶ場合の権限。現時点では追加権限なし。
resource "aws_iam_role" "ecs_task" {
  name               = "${var.name_prefix}-task"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
}

# 既存 EC2 がデプロイ用ロールを引き受けられるようにする。
data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "deploy" {
  name               = "${var.name_prefix}-deploy"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

# EC2 に IAM ロールを付けるときは instance profile を介する。
resource "aws_iam_instance_profile" "deploy" {
  name = "${var.name_prefix}-deploy"
  role = aws_iam_role.deploy.name
}

# 既存 EC2 への関連付けは AWS CLI で一度だけ行う（README を参照）。
# Terraform の AWS provider はこの関連付けを管理するリソースを持たない。

data "aws_iam_policy_document" "deploy" {
  # ECR ログイン用 token の取得。AWS の仕様上、リソースを * にする。
  statement {
    sid       = "GetEcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  # イメージの push 権限は、このプロトタイプの ECR repository に限定する。
  statement {
    sid = "PushImage"
    actions = [
      "ecr:BatchCheckLayerAvailability", "ecr:CompleteLayerUpload",
      "ecr:DescribeImages", "ecr:InitiateLayerUpload",
      "ecr:PutImage", "ecr:UploadLayerPart"
    ]
    resources = [aws_ecr_repository.app.arn]
  }

  # 現在のサービスとタスク定義を読み、次の revision の元にする。
  statement {
    sid       = "ReadEcs"
    actions   = ["ecs:DescribeServices", "ecs:DescribeTaskDefinition"]
    resources = ["*"]
  }

  # 新しいタスク定義を登録する。登録 API には既存 ARN がないため *。
  statement {
    sid       = "RegisterTaskDefinition"
    actions   = ["ecs:RegisterTaskDefinition"]
    resources = ["*"]
  }

  # 更新できるサービスは stg の 1 つだけに絞る。
  statement {
    sid       = "UpdateStgService"
    actions   = ["ecs:UpdateService"]
    resources = [aws_ecs_service.stg.id]
  }

  # 登録するタスク定義へ ECS 用ロールを渡すための権限。
  statement {
    sid       = "PassEcsRoles"
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.ecs_execution.arn, aws_iam_role.ecs_task.arn]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "deploy" {
  name   = "deploy-stg"
  role   = aws_iam_role.deploy.id
  policy = data.aws_iam_policy_document.deploy.json
}
