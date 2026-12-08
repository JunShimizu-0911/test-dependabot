# 既存リソースの ID は data source で参照する。ここでは作り直さない。
variable "vpc_id" {
  description = "既存 VPC の ID"
  type        = string
  default     = "vpc-07cfbd669e5038dcd"
}

variable "internet_gateway_id" {
  description = "既存 VPC に接続済みの IGW の ID"
  type        = string
  default     = "igw-038775c13b5c45ad9"
}

# ECR、ECS、ALB などに共通の名前を付け、検証用リソースを見分けやすくする。
variable "name_prefix" {
  description = "作成する AWS リソース名の接頭辞"
  type        = string
  default     = "maintenance-deploy-stg"
}

# 既存 VPC 内で未使用の範囲を指定する。AZ と CIDR を 1 対 1 で対応させる。
variable "subnet_cidrs" {
  description = "未使用の 10.10.2.0/24 内から切り出す CIDR"
  type        = map(string)
  default = {
    "ap-northeast-1a" = "10.10.2.0/26"
    "ap-northeast-1c" = "10.10.2.64/26"
  }
}
