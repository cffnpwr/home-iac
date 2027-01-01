locals {
  vultr_terraform_actions = [
    "account.user.*",
    "compute.instance.*",
    "compute.iso.*",
    "iam.policy.*",
    "network.firewall.*",
  ]
}

# NOTE: vultr_userのpasswordは必須の引数のためランダム生成
resource "random_password" "vultr_terraform" {
  length = 32
}

# NOTE: CIがVultr providerとmodules/vultr/scriptsで使うAPIキーのservice user
resource "vultr_user" "terraform" {
  name         = "terraform"
  email        = "vultr-terraform@cffnpwr.dev"
  password     = random_password.vultr_terraform.result
  api_enabled  = true
  service_user = true
}

resource "vultr_organization_policy" "terraform" {
  name        = "terraform"
  description = "Terraform in CI of cffnpwr/home-iac"

  document {
    version = "2026-03-20"
    statement {
      effect    = "Allow"
      actions   = local.vultr_terraform_actions
      resources = ["*"]
    }
  }
}

resource "vultr_organization_policy_user_attachment" "terraform" {
  policy_id = vultr_organization_policy.terraform.id
  user_id   = vultr_user.terraform.id
}

moved {
  from = random_password.vultr_terraform["apply"]
  to   = random_password.vultr_terraform
}

moved {
  from = vultr_user.terraform["apply"]
  to   = vultr_user.terraform
}

moved {
  from = vultr_organization_policy.terraform["apply"]
  to   = vultr_organization_policy.terraform
}

moved {
  from = vultr_organization_policy_user_attachment.terraform["apply"]
  to   = vultr_organization_policy_user_attachment.terraform
}
