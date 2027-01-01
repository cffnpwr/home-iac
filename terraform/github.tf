locals {
  repository = "home-iac"
}

resource "github_repository_environment" "terraform" {
  repository  = local.repository
  environment = "terraform"
}

moved {
  from = github_repository_environment.terraform_apply
  to   = github_repository_environment.terraform
}

resource "github_repository_environment" "sealed_secrets_reseal" {
  repository  = local.repository
  environment = "sealed-secrets-reseal"

  deployment_branch_policy {
    protected_branches     = false
    custom_branch_policies = true
  }
}

resource "github_repository_environment_deployment_policy" "sealed_secrets_reseal_main" {
  repository     = github_repository_environment.sealed_secrets_reseal.repository
  environment    = github_repository_environment.sealed_secrets_reseal.environment
  branch_pattern = "main"
}

locals {
  terraform_variables = {
    APPLY_APP_CLIENT_ID = local.terraform_secrets["APPLY_APP_CLIENT_ID"]
  }
  terraform_environment_secrets = {
    VULTR_API_KEY                         = vultr_user.terraform.api_key
    POCKET_ID_ACCESS_CLIENT_SECRET        = local.terraform_secrets["POCKET_ID_ACCESS_CLIENT_SECRET"]
    CLOUDFLARE_API_TOKEN                  = local.terraform_secrets["CLOUDFLARE_API_TOKEN"]
    GOOGLE_WORKSPACE_ACCESS_CLIENT_SECRET = local.terraform_secrets["GOOGLE_WORKSPACE_ACCESS_CLIENT_SECRET"]
    APPLY_APP_PRIVATE_KEY                 = local.terraform_secrets["APPLY_APP_PRIVATE_KEY"]
  }

  reseal_variables = {
    SEALED_SECRETS_CERT = tls_self_signed_cert.sealed_secrets.cert_pem
  }
  reseal_environment_secrets = {
    AWS_ACCESS_KEY_ID            = cloudflare_account_token.sealed_secrets_reseal.id
    AWS_SECRET_ACCESS_KEY        = sha256(cloudflare_account_token.sealed_secrets_reseal.value)
    SEALED_SECRETS_DATA_HMAC_KEY = random_bytes.sealed_secrets_data_hmac_key.hex
  }
}

resource "github_actions_environment_secret" "terraform" {
  for_each = local.terraform_environment_secrets

  repository  = local.repository
  environment = github_repository_environment.terraform.environment
  secret_name = each.key
  value       = each.value
}

resource "github_actions_environment_secret" "sealed_secrets_reseal" {
  for_each = local.reseal_environment_secrets

  repository  = local.repository
  environment = github_repository_environment.sealed_secrets_reseal.environment
  secret_name = each.key
  value       = each.value
}

resource "github_actions_environment_variable" "terraform" {
  for_each = local.terraform_variables

  repository    = local.repository
  environment   = github_repository_environment.terraform.environment
  variable_name = each.key
  value         = each.value
}

resource "github_actions_environment_variable" "sealed_secrets_reseal" {
  for_each = local.reseal_variables

  repository    = local.repository
  environment   = github_repository_environment.sealed_secrets_reseal.environment
  variable_name = each.key
  value         = each.value
}
