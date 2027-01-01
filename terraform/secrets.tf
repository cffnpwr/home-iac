data "sops_file" "terraform" {
  source_file = "${path.module}/secrets/terraform.yaml"
}

locals {
  terraform_secrets = data.sops_file.terraform.data
}
