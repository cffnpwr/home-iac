# Terraformのplan・apply

## 通常のplan・apply

### Prerequisites

- リポジトリのrootで作業し、`mise install`でツールをインストール済みである。
- `gh auth login`で`home-iac`とActionsを操作できる。
- apply用GitHub Appが`home-iac`へインストール済みで、Client IDと秘密鍵を利用できる。
- R2のS3互換APIを使うアクセスキーIDとシークレットアクセスキーを利用できる。
- 読み書きできるCloudflare APIトークンを利用できる。手元のproviderとCI environmentへ同じトークンを使う。
- CIのapplyと同等の権限を持つVultr APIキーを利用できる。
- Access用のGoogle Workspace OAuthクライアントシークレットとPocket ID OIDCクライアントシークレットを利用できる。
- `terraform/secrets/`を復号できる既存のage identityを利用できる。
- plan/apply用の`terraform`とreseal用の`sealed-secrets-reseal` GitHub environmentを維持できる。

### 手順

1. `terraform/secrets/terraform.yaml`にR2・Cloudflare・Vultr・OAuth・apply用GitHub Appの認証情報を設定する。
   `mise run tf`が必要な値を復号するため、shellの環境変数へ個別に設定する必要はない。

   ```sh
   sops edit terraform/secrets/terraform.yaml
   ```

   age identityがsopsの既定のidentity fileから読めない場合だけ`SOPS_AGE_KEY`を設定する。

2. 変更をplanする。

   ```sh
   mise run tf plan
   ```

3. planの変更内容を確認する。Vultrインスタンスの置換と`tls_locally_signed_cert.talos_client`の置換が同時に含まれる場合はapplyせず、次のコマンドで証明書だけを先に更新し、成功後に手順2へ戻る。

   ```sh
   gh workflow run terraform-apply.yaml --repo cffnpwr/home-iac --ref main
   gh run list --repo cffnpwr/home-iac --workflow terraform-apply.yaml --event workflow_dispatch --limit 1
   gh run watch <対象run ID> --repo cffnpwr/home-iac --exit-status
   ```

4. 確認した変更をapplyする。

   ```sh
   mise run tf apply
   ```

## 複数root・NetBirdからの移行

### Prerequisites

- 現在のリポジトリのrootに、単一rootへ移行したrevisionがある。旧`terraform/`・`terraform/bootstrap/`・NetBird専用rootを持つ変更前のrevisionを特定済みである。
- 現在のrootで`mise install`済みで、`../home-iac-pre-migration`が存在しない。
- 手元からNetBirdをdestroyでき、旧main・bootstrapのstateをpullできる認証情報を利用できる。
- 現在のrootでapply用GitHub App、R2、Cloudflare、Vultr、OAuth、age identityの各認証情報を利用できる。plan・applyには同じGitHub AppとCloudflare APIトークンを使い、Vultrも同等の権限を使う。
- Cloudflare R2の`home-iac-netbird-backup`を確認でき、必要なbackupを退避済みである。
- 自宅LANから`kubectl`でArgo CDへ接続できる。NetBirdをdestroyした後は旧CI actionからクラスタへ接続できない。

### 手順

1. 現在のrootの`terraform/secrets/terraform.yaml`にR2・Cloudflare・Vultr・OAuth・apply用GitHub Appの認証情報を設定する。

   ```sh
   sops edit terraform/secrets/terraform.yaml
   ```

   age identityがsopsの既定のidentity fileから読めない場合だけ`SOPS_AGE_KEY`を設定する。

2. 変更前のrevisionを旧worktreeへcheckoutし、NetBird管理PATだけを設定して旧NetBird rootをdestroyする。
   その他の認証情報は現在のsopsからwrapperが復号する。

   ```sh
   old_worktree=../home-iac-pre-migration
   git worktree add "$old_worktree" <変更前のrevision>
   export NB_PAT=<旧NetBirdの管理PAT>
   bash terraform/scripts/terraform.sh -chdir="$old_worktree/terraform/netbird" init
   bash terraform/scripts/terraform.sh -chdir="$old_worktree/terraform/netbird" destroy
   unset NB_PAT
   ```

3. 同じ旧worktreeからmain・bootstrapのstateを現在のrootの一時ファイルへ取得する。

   ```sh
   mkdir -p .tmp
   bash terraform/scripts/terraform.sh -chdir="$old_worktree/terraform" state pull > .tmp/terraform.tfstate
   bash terraform/scripts/terraform.sh -chdir="$old_worktree/terraform/bootstrap" state pull > .tmp/bootstrap.tfstate
   ```

4. data sourceを除くbootstrapの管理リソースをmainのstateへ移し、R2のmain stateへpushする。

   ```sh
   terraform -chdir=terraform state list -state=../.tmp/bootstrap.tfstate |
     while IFS= read -r address; do
       case "$address" in
         data.*) continue ;;
       esac
       terraform -chdir=terraform state mv \
         -state=../.tmp/bootstrap.tfstate \
         -state-out=../.tmp/terraform.tfstate \
         "$address" "$address"
     done
   mise run tf state push ../.tmp/terraform.tfstate
   ```

5. R2の`home-iac-netbird-backup`に残るbackupを確認する。不要なオブジェクトをすべて削除してbucketを空にし、Terraformがbucketを削除できる状態にする。

6. 移行後のrootをplanし、Talos・Sealed Secretsの鍵が再生成されず、既存のTalos・Sealed Secretsリソースを置換しないことを確認する。意図しない再生成や置換がある場合はapplyしない。

   ```sh
   mise run tf plan
   ```

7. 確認した変更をapplyする。

   ```sh
   mise run tf apply
   ```

8. Argo CDのApplicationを表示し、NetBird、NetBird Operator、NetworkRouterが削除されたことを確認する。

   ```sh
   kubectl get applications.argoproj.io -A
   ```

9. stateの一時ファイルと旧worktreeを削除し、shellの認証情報と作業用変数を消す。

   ```sh
   rm -f .tmp/terraform.tfstate .tmp/bootstrap.tfstate
   git worktree remove "$old_worktree"
   unset old_worktree SOPS_AGE_KEY
   ```
