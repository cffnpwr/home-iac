resource "tls_private_key" "sealed_secrets" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "tls_self_signed_cert" "sealed_secrets" {
  private_key_pem = tls_private_key.sealed_secrets.private_key_pem

  subject {
    common_name  = "sealed-secret"
    organization = "sealed-secret"
  }

  validity_period_hours = 87600 # 10 years
  allowed_uses          = ["encipher_only"]
  is_ca_certificate     = true
}

# NOTE: 改竄検知に使うHMACの鍵
resource "random_bytes" "sealed_secrets_data_hmac_key" {
  length = 32
}

data "cloudflare_account_api_token_permission_groups_list" "r2_bucket_item_read" {
  account_id = local.cloudflare_account_id
  name       = "Workers%20R2%20Storage%20Bucket%20Item%20Read"
}

resource "cloudflare_account_token" "sealed_secrets_reseal" {
  account_id = local.cloudflare_account_id
  name       = "${local.cloudflare_account_token_name_prefix}sealed-secrets-reseal"

  policies = [{
    effect = "allow"
    permission_groups = [{
      id = one(data.cloudflare_account_api_token_permission_groups_list.r2_bucket_item_read.result).id
    }]
    resources = jsonencode({
      "com.cloudflare.edge.r2.bucket.${local.cloudflare_account_id}_default_${cloudflare_r2_bucket.tfstate.name}" = "*"
    })
  }]
}

resource "cloudflare_r2_bucket" "sealed_secrets_keys" {
  account_id = local.cloudflare_account_id
  name       = "home-iac-sealed-secrets-keys"
}

data "cloudflare_account_api_token_permission_groups_list" "r2_bucket_item_write" {
  account_id = local.cloudflare_account_id
  name       = "Workers%20R2%20Storage%20Bucket%20Item%20Write"
}

resource "cloudflare_account_token" "sealed_secrets_backup" {
  account_id = local.cloudflare_account_id
  name       = "${local.cloudflare_account_token_name_prefix}sealed-secrets-backup"

  policies = [{
    effect = "allow"
    permission_groups = [{
      id = one(data.cloudflare_account_api_token_permission_groups_list.r2_bucket_item_write.result).id
    }]
    resources = jsonencode({
      "com.cloudflare.edge.r2.bucket.${local.cloudflare_account_id}_default_${cloudflare_r2_bucket.sealed_secrets_keys.name}" = "*"
    })
  }]
}
