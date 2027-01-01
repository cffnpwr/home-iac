locals {
  cloudflare_account_id = "086a84b440e09bc83330fe07f1966f5d"
  # NOTE: アカウントトークンには説明を設定できないため、ダッシュボードで人が作成したトークンと名前で区別する
  #       ほかのリポジトリが作成したトークンと区別するため、リポジトリ名も付ける
  cloudflare_account_token_name_prefix = "[managed by terraform] home-iac/"
}

resource "cloudflare_r2_bucket" "tfstate" {
  account_id = local.cloudflare_account_id
  name       = "home-iac-tfstate"

  lifecycle {
    # NOTE: 破棄すると全リソースのstateが失われる
    prevent_destroy = true
  }
}
