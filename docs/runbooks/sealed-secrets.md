# kubesealでのSealedSecretの作成

## 単一の値からSealedSecretを作成する

### Prerequisites

- リポジトリのrootで作業し、`mise install`でツールをインストール済みである。
- 作成先のapplication directoryと`kustomization.yaml`が存在する。
- `kubernetes/apps/sealed-secrets/cert.pem`がsealed-secrets controllerの最新証明書である。
- 値を標準出力へ書き出す`<value-command>`を用意済みである。出力の末尾の改行も値に含まれる。

### 手順

1. 証明書とSHA-256 fingerprintをshell変数へ設定する。

   ```sh
   cert=kubernetes/apps/sealed-secrets/cert.pem
   export cert_sha256=$(openssl x509 -in "$cert" -noout -fingerprint -sha256 | cut -d = -f 2 | tr -d : | tr '[:upper:]' '[:lower:]')
   ```

2. 値を標準入力で渡して暗号化し、証明書のfingerprintを`home-iac/cert-sha256`アノテーションへ記録する。コマンドラインの引数に平文の値を書かない。

   ```sh
   <value-command> \
     | kubectl create secret generic <name> --namespace <namespace> --from-file=<key>=/dev/stdin --dry-run=client -o json \
     | kubeseal --cert "$cert" --format json \
     | yq -p json -o yaml '.metadata.annotations["home-iac/cert-sha256"] = strenv(cert_sha256)' \
     > kubernetes/apps/<app>/<name>.yaml
   ```

3. 作成したファイルを`kubernetes/apps/<app>/kustomization.yaml`の`resources`へ追加する。2つ目以降のキーは「キーの追加・値の更新」の手順で追加する。

## SecretのマニフェストからSealedSecretを作成する

### Prerequisites

- リポジトリのrootで作業し、`mise install`でツールをインストール済みである。
- 作成先のapplication directoryと`kustomization.yaml`が存在する。
- `kubernetes/apps/sealed-secrets/cert.pem`がsealed-secrets controllerの最新証明書である。
- `.tmp/`を平文の一時ファイル専用に使い、commitしない。

### 手順

1. 証明書とSHA-256 fingerprintをshell変数へ設定し、ownerだけが読み書きできる一時ファイルを作成する。

   ```sh
   cert=kubernetes/apps/sealed-secrets/cert.pem
   export cert_sha256=$(openssl x509 -in "$cert" -noout -fingerprint -sha256 | cut -d = -f 2 | tr -d : | tr '[:upper:]' '[:lower:]')
   secret_file=.tmp/<name>-secret.yaml
   (umask 077 && : > "$secret_file")
   ```

2. 一時ファイルへSecretマニフェストを書く。値は`stringData`を使い、metadataの`name`と`namespace`をSealedSecretと一致させる。

   ```yaml
   apiVersion: v1
   kind: Secret
   metadata:
     name: <name>
     namespace: <namespace>
   stringData:
     <key>: <value>
   ```

3. マニフェストを暗号化してSealedSecretを作成し、直ちに平文の一時ファイルを削除する。

   ```sh
   kubeseal --cert "$cert" --format json < "$secret_file" \
     | yq -p json -o yaml '.metadata.annotations["home-iac/cert-sha256"] = strenv(cert_sha256)' \
     > kubernetes/apps/<app>/<name>.yaml
   rm -f "$secret_file"
   unset secret_file
   ```

4. 作成したファイルを`kubernetes/apps/<app>/kustomization.yaml`の`resources`へ追加する。

## キーの追加・値の更新

### Prerequisites

- 対象のSealedSecretと、それを登録した`kustomization.yaml`が存在する。
- リポジトリのrootで作業し、`mise install`でツールをインストール済みである。
- 値を標準出力へ書き出す`<value-command>`を用意済みである。
- 更新後にmainへマージでき、Argo CDの同期と必要なPodの再起動を実施できる。

### 手順

1. 証明書のfingerprintを計算し、対象ファイルの`home-iac/cert-sha256`と一致することを確認する。一致しない場合は、先に「鍵が更新されたときの再暗号化」を完了する。

   ```sh
   cert=kubernetes/apps/sealed-secrets/cert.pem
   export cert_sha256=$(openssl x509 -in "$cert" -noout -fingerprint -sha256 | cut -d = -f 2 | tr -d : | tr '[:upper:]' '[:lower:]')
   test "$(yq '.metadata.annotations["home-iac/cert-sha256"]' kubernetes/apps/<app>/<name>.yaml)" = "$cert_sha256"
   ```

2. 値を暗号化して`spec.encryptedData`へ書き込む。既存のキーでは値を置き換え、新しいキーでは項目を追加する。

   ```sh
   export encrypted=$(<value-command> \
     | kubeseal --raw --cert "$cert" --namespace <namespace> --name <name> --from-file=/dev/stdin)
   yq -i '.spec.encryptedData["<key>"] = strenv(encrypted)' kubernetes/apps/<app>/<name>.yaml
   unset encrypted
   ```

3. 変更をcommitしてmainへマージし、Argo CDが対象applicationを同期するまで待つ。

4. Secretの値を更新した場合は、その値を環境変数で参照するPodを再起動する。Reloaderの対象では自動で再起動される。Deployment・DaemonSet・StatefulSetでは次のコマンドを使う。

   ```sh
   kubectl rollout restart -n <namespace> <deployment|daemonset|statefulset>/<name>
   kubectl rollout status -n <namespace> <deployment|daemonset|statefulset>/<name>
   ```

   それ以外のcontrollerではlabel selectorで対象Podだけを削除して作り直す。

   ```sh
   kubectl delete pod -n <namespace> -l <label-selector>
   ```

## 鍵が更新されたときの再暗号化

### Prerequisites

- sealed-secrets controllerが新しい鍵を追加し、鍵のbackupが完了している。
- Reseal SealedSecrets workflowを確認できる。自動PRがある場合は最新の証明書と全SealedSecretの再暗号化を含むことを確認済みである。
- 手元で再暗号化する場合は、最新のmainをcheckoutして`mise install`済みで、`kubectl`がcontrollerへ接続できる。
- 手元で再暗号化する場合は、workflowが更新した`kubernetes/apps/sealed-secrets/cert.pem`を含む変更を取得済みである。

### 手順

1. 最新のworkflow runを確認する。自動PRが作成されていれば内容を確認してマージし、手順4へ進む。クラスタへの接続失敗でPRが作成されない場合だけ、以降の手順を手元で実行する。

   ```sh
   gh run list --repo cffnpwr/home-iac --workflow reseal-sealed-secrets.yaml --limit 5
   gh pr list --repo cffnpwr/home-iac --state open --json number,title,headRefName \
     --jq '.[] | select(.headRefName | startswith("reseal-sealed-secrets/"))'
   ```

2. controllerで全SealedSecretを再暗号化する。`kubernetes/`以下のうち、最新証明書のfingerprintと`home-iac/cert-sha256`が一致しないファイルが更新される。

   ```sh
   mise run sealed-secrets:reseal
   ```

3. 差分に平文の秘密情報が含まれないことと、対象の全SealedSecretが新しいfingerprintへ更新されたことを確認し、変更をcommitしてmainへマージする。

4. Argo CDが全対象applicationを同期するまで待つ。古い鍵を削除するJobは、すべてのSealedSecretを最新の鍵で復号できる場合だけ古い鍵を削除するため、同期完了までは削除されない。
