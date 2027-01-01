# クラスタの初回構築

## Prerequisites

- リポジトリのrootで作業し、`mise install`でツールをインストール済みである。
- GitHub Appを作成して`home-iac`へインストールできる。`gh auth login`でもリポジトリを管理できる。
- Vultrのservice userとIAM policyを管理できるAPIキーを用意済みである。
- 読み書きできるCloudflareアカウントAPIトークンを用意済みである。必要な権限は次のとおり。
  - Account API Tokens Write
  - Workers R2 Storage Write
  - Access: Apps Write
  - Access: Organizations, Identity Providers, and Groups Write
  - Access: Policies Write
  - Cloudflare One Connector: cloudflared Write
  - Email Sending Write
  - DNS Write
  - Zone Read
  - Zero Trust Write
- R2のS3互換APIを使うアクセスキーIDとシークレットアクセスキーを用意済みである。
- Access用のGoogle Workspace OAuthクライアントシークレットとPocket ID OIDCクライアントシークレットを用意済みである。
- `terraform/secrets/`を復号できる既存のage identityを用意済みである。
- RPi4のSDカード、各serverのUSBメモリ、および各機器のUEFI・ブートメニューを操作できる。

## 手順

1. apply用GitHub Appを用意する。cffnpwr/actionsの[create-github-app](https://github.com/cffnpwr/actions/tree/main/modules/github-app)の手順で作成するか、
   既存のapply用Appのinstallationへ`home-iac`を追加する。
   Client IDと秘密鍵をsecret managerに保存し、秘密鍵のファイルパスを控える。

2. `terraform/secrets/terraform.yaml`にR2・Cloudflare・Vultr・OAuth・apply用GitHub Appの認証情報を設定する。
   `mise run tf`が必要な値を復号するため、shellの環境変数へ個別に設定する必要はない。

   ```sh
   sops edit terraform/secrets/terraform.yaml
   ```

   age identityがsopsの既定のidentity fileから読めない場合だけ`SOPS_AGE_KEY`を設定する。

3. stateを保存するR2 bucketがないため、`terraform/backend_override.tf`でlocal backendを指定して初期化する。

   ```hcl
   terraform {
     backend "local" {}
   }
   ```

   ```sh
   mise run tf init
   ```

4. RPi4と全serverのboot imageを生成するため、image factoryのdata sourceだけをapplyしてURLを取得する。

   ```sh
   mise run tf apply \
     -target=module.rpi4.data.talos_image_factory_urls.this \
     -target=module.cpwr_svr1.data.talos_image_factory_urls.this \
     -target=module.cpwr_svr2.data.talos_image_factory_urls.this \
     -target=module.cpwr_svr3.data.talos_image_factory_urls.this
   mise run tf state show module.rpi4.data.talos_image_factory_urls.this
   mise run tf output -json server_iso_urls
   ```

5. RPi4では、手順4の`metal-arm64.raw.xz`のURLからイメージをダウンロードしてSDカードへ書き込み、RPi4へ挿して起動する。

   ```sh
   curl -LO <RPi4のイメージURL>
   xz -d metal-arm64.raw.xz
   sudo dd if=metal-arm64.raw of=<SDカードのデバイス> conv=fsync bs=4M
   ```

6. 各serverでは、手順4の`server_iso_urls`から対象serverのURLを選び、ISOをUSBメモリへ書き込む。
   UEFIでSecure Bootを有効にしてSetup Modeにし、USBメモリから起動する。
   初回のブートメニューでは`Enroll Secure Boot keys: auto`を選ぶ。

   ```sh
   curl -LO <対象serverのISO URL>
   sudo dd if=metal-amd64-secureboot.iso of=<USBメモリのデバイス> conv=fsync bs=4M
   ```

7. machine configの適用、RPi4でのbootstrap、全serverの参加、Vultr workerの作成をまとめてplanする。

   ```sh
   mise run tf plan
   ```

8. planで既存のsopsの秘密鍵を再生成しないこと、想定外のTalos・Sealed Secretsリソースの置換がないことを確認する。

9. planした内容をapplyする。serverが再起動してISOのブートメニューへ戻った場合はUSBメモリを取り外し、インストール先から起動する。

   ```sh
   mise run tf apply
   ```

10. 後の作業に使うtalosconfigを取得する。

    ```sh
    (umask 077 && mise run tf output -raw talosconfig > .tmp/talosconfig)
    export TALOSCONFIG="$PWD/.tmp/talosconfig"
    ```

11. `terraform/backend_override.tf`を削除してR2 backendへstateを移行する。`terraform init`の確認画面でlocal stateのコピーを承認する。

    ```sh
    rm terraform/backend_override.tf
    mise run tf init -migrate-state
    ```

12. `terraform` environmentへage identityを`SOPS_AGE_KEY`として登録する。

    ```sh
    gh secret set SOPS_AGE_KEY --repo cffnpwr/home-iac --env terraform
    ```

13. VultrコンソールのManage Organization > Usersで、Terraformが作成した`terraform`のservice userを開く。
    API AccessのAccess Control ListでAny IPv4とAny IPv6を有効にする。

14. reseal用・backup用GitHub Appを作成する。各画面でAppを作成して`home-iac`だけにインストールする。
    reseal用のClient IDと秘密鍵は`sealed-secrets-reseal` environmentへ、backup用のClient IDと秘密鍵はSealedSecretへ登録する。

    ```sh
    (umask 077 && mise run tf output -raw sealed_secrets_cert > .tmp/sealed-secrets-cert.pem)
    export SEALED_SECRETS_CERT_FILE="$PWD/.tmp/sealed-secrets-cert.pem"
    mise run github:create-app:reseal
    mise run github:create-app:backup
    ```

    非GUI環境では、各タスクへ`--listen-port 8080`を指定し、実行前に別のterminalで`ssh -L 8080:127.0.0.1:8080 <ホスト>`を実行してポートを転送する。

15. この手順で作成した一時ファイルとダウンロードしたimageを削除し、shellから認証情報を消す。

    ```sh
    rm -f terraform/terraform.tfstate terraform/terraform.tfstate.backup \
      .tmp/talosconfig .tmp/sealed-secrets-cert.pem \
      metal-arm64.raw metal-arm64.raw.xz metal-amd64-secureboot.iso
    unset SOPS_AGE_KEY SEALED_SECRETS_CERT_FILE TALOSCONFIG
    ```
