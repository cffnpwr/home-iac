#!/usr/bin/env bash
set -euo pipefail

# NOTE: CIでは各workflowが必要な環境変数を設定する。手元ではsopsからprovider・backend用の値だけを復号する。
if [ "${TF_IN_AUTOMATION:-}" != true ]; then
  secrets=$(sops decrypt --output-type json secrets/terraform.yaml)
  set -a
  eval "$(printf '%s' "$secrets" |
    yq -p json -o shell 'pick(["AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY", "CLOUDFLARE_API_TOKEN", "VULTR_API_KEY"])')"
  set +a
  unset secrets

  if [ -z "${GITHUB_TOKEN:-}" ]; then
    GITHUB_TOKEN=$(gh auth token)
    export GITHUB_TOKEN
  fi
fi

exec terraform "$@"
