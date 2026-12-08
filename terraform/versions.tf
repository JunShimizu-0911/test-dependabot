# Terraform CLI と AWS provider の対応版を固定する。
# .terraform.lock.hcl には実際に取得した provider の版が記録される。
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

# このプロトタイプの全リソースを東京リージョンに作成する。
provider "aws" {
  region = "ap-northeast-1"

  # Terraform が作成するタグ対応リソースへ、共通の管理タグを付ける。
  # 既存 VPC・IGW は data source で参照するだけなので変更しない。
  default_tags {
    tags = {
      Author      = "shimizu"
      CreatedDate = "2026-12-08"
      Owner       = "shimizu"
      Project     = "maintenance-deploy"
    }
  }
}
