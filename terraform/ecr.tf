# Docker イメージの保存先。deploy_stg.sh がコミット SHA をタグに使う。
resource "aws_ecr_repository" "app" {
  name                 = var.name_prefix
  image_tag_mutability = "IMMUTABLE" # 同じ SHA タグを別イメージで上書きしない。
  force_delete         = false       # 誤って repository を消す際のイメージ一括削除を避ける。

  image_scanning_configuration {
    # push したイメージに含まれる既知の脆弱性を検査する。
    scan_on_push = true
  }
}
