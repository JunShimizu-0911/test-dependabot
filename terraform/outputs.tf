# apply 後にブラウザーや curl で確認する URL。
output "alb_url" {
  value = "http://${aws_lb.stg.dns_name}"
}

# deploy_stg.sh が push するイメージの保存先。
output "ecr_repository_url" {
  value = aws_ecr_repository.app.repository_url
}

output "ecs_cluster_name" {
  value = aws_ecs_cluster.stg.name
}

output "ecs_service_name" {
  value = aws_ecs_service.stg.name
}

# 既存 EC2 に手動で関連付ける際に使う名前。
output "ec2_instance_profile_name" {
  value = aws_iam_instance_profile.deploy.name
}
