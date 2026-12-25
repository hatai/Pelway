# 鍵の作り直し（ローテーション）

漏れた疑いのある鍵や、チームを抜けた人が知っている鍵を新しくし、古い値を使えなくする手順。鍵に触る操作は、すべて人間が自分の端末と画面で行う（[human-actions.md](human-actions.md) の H40〜H42）。エージェントに値を渡さない。

## いつ作り直すか

| きっかけ | 作り直すもの |
|---|---|
| 値が漏れた疑いがある | 漏れた疑いのある値。age 鍵（`age.txt`）が漏れた疑いなら、その鍵で暗号化した値のすべてと age 鍵 |
| 人が抜けた | その人の App の秘密鍵と、その人が値を知っている webhook・リポジトリの Secret |
| PC を替えた・なくした | その PC に置いていた値のすべてと age 鍵 |
| 共通の webhook の持ち主が替わった | 共通の webhook と、それを登録したリポジトリの Secret |

- 共通の webhook とは、リポジトリの Secret（`GROKBOT_WEBHOOK_URL`・`GROKBOT_WEBHOOK_AUTH`）に登録した、全員の通知が届く 1 本のこと。持ち主は Grok Bot の構成の manifest（#740 で作る `docs/agents/grokbot/manifest.toml`）に login で書く。持ち主が替わったら、manifest を直し、必ず作り直す。
- 値は人の間で受け渡さない。App の秘密鍵は 1 人ずつ発行し、webhook は自分の Grok Bot のものを使う。

## 進める順番

- **漏れた疑いがあるとき**は、先に古い値を無効にする。その間に届かない通知は、指揮役の巡回が補う。
- **それ以外**は、新しい値で届くことを確かめてから、古い値を無効にする。
- どちらでも、最後に「古い値は拒否され、新しい値は通る」の両方を確かめる。片方しか確かめられなかったら、終わったことにせず、確かめられなかったものを記録する。

記録に残すのは、日付・対象の名前・HTTP ステータス・件数だけにする。値・URL・鍵の一部は、Issue・PR・ログ・スクリーンショットのどこにも残さない。

## 確かめるための関数

作業する端末の bash で、リポジトリの checkout の中に移ってから貼って使う（`fnox` と `age-keygen` の版は `mise.toml` が決めるため、外では動かない）。以降のコマンドも同じ場所で打つ。値は引数の表示やシェルの履歴に残らず、出力は HTTP ステータスの 3 桁だけになる。`set -x` は使わない。

```bash
set +x

# webhook_status <URL> <Authorization の値全体>: テスト通知を 1 通送り、HTTP ステータスを出す
webhook_status() {
  local esc_url="${1//\\/\\\\}" esc_auth="${2//\\/\\\\}"
  printf 'url = "%s"\nheader = "Authorization: %s"\n' "${esc_url//\"/\\\"}" "${esc_auth//\"/\\\"}" |
    curl -q --silent --max-time 10 --output /dev/null --write-out '%{http_code}\n' \
      --header 'Content-Type: application/json' \
      --data '{"schema":"pelway.github-notify/v2","urgency":"digest","repo":"hatai/Pelway","event":"test","action":null,"pr_number":null,"head_branch":null,"head_sha":null,"merged":null,"conclusion":null,"workflow_name":null,"run_url":null,"actor":null,"occurred_at":null}' \
      --config -
}

# app_key_status <fnox 設定> <App ID の名前> <秘密鍵の名前>: その鍵で GitHub に App として認証し、HTTP ステータスを出す
app_key_status() {
  local id now body sig
  b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
  id="$(fnox -c "$1" get "$2")" || return 1
  now="$(date +%s)"
  body="$(printf '{"alg":"RS256","typ":"JWT"}' | b64url).$(printf '{"iat":%d,"exp":%d,"iss":"%s"}' "$((now - 60))" "$((now + 300))" "$id" | b64url)"
  sig="$(printf '%s' "$body" | openssl dgst -sha256 -sign <(fnox -c "$1" get "$3") -binary | b64url)"
  [ -n "$sig" ] || { echo "署名できない（鍵を読めていない）" >&2; return 1; }
  printf 'header = "Authorization: Bearer %s.%s"\n' "$body" "$sig" |
    curl -q --silent --max-time 10 --output /dev/null --write-out '%{http_code}\n' --config - https://api.github.com/app
}
```

結果の読み方:

| 出力 | 意味 |
|---|---|
| 2xx | その値はまだ使える |
| 401・403・404・410 | 拒否された。古い値ならこれが正しい。ただし `app_key_status` で鍵の拒否を示すのは 401 だけで、404 は App ID の間違いを示す |
| `000`・429・5xx | 届いていないか、相手の一時的な不調。確かめたことにせず、やり直す |

## Grok Bot のルーティンの webhook

作り直せるのは、そのルーティンの持ち主の bot だけ。見張り役 `agent-watch` が読む値は `~/.config/pelway-agent-notify/fnox.toml` にある（形は [dev-environment.md](../dev-environment.md)「通知用の秘密（agent-watch の fnox 設定と age 鍵）」）。`PELWAY_NOTIFY_FNOX_CONFIG` で場所を変えているときは、その場所に読み替える。

1. 古い設定を退避する。

   ```bash
   dir=~/.config/pelway-agent-notify
   cp -p "$dir/fnox.toml" "$dir/fnox.toml.bak"
   ```

2. age 鍵も作り直すときだけ、鍵を替える。古い設定は、退避した古い鍵で読むように直す。

   ```bash
   mv "$dir/age.txt" "$dir/age.txt.bak"
   sed -i 's|/age\.txt"|/age.txt.bak"|' "$dir/fnox.toml.bak"
   (umask 077 && age-keygen -o "$dir/age.txt" 2>/dev/null)
   sed -i "s|^recipients = .*|recipients = [\"$(age-keygen -y "$dir/age.txt")\"]|" "$dir/fnox.toml"
   ```

3. **新しい値の発行**: 持ち主が Grok Bot にルーティンの webhook の作り直しを頼み、新しい URL と鍵を自分の画面で受け取る。
4. **差し替え**: 2 つとも登録する。入力は画面に出ない。

   ```bash
   for name in PELWAY_NOTIFY_WEBHOOK_URL PELWAY_NOTIFY_WEBHOOK_KEY; do
     read -rsp "$name: " value && echo
     printf '%s' "$value" | fnox -c "$dir/fnox.toml" set --provider notify_age "$name" >/dev/null
   done; unset value
   ```

   `agent-watch` は送るたびに設定を読むので、再起動は要らない。
5. 古いルーティン（または古い webhook）を、持ち主の bot が消す。
6. **古い値が無効になったことの確認**: 1 行目が 2xx、2 行目が拒否になる。

   ```bash
   for cfg in "$dir/fnox.toml" "$dir/fnox.toml.bak"; do
     webhook_status "$(fnox -c "$cfg" get PELWAY_NOTIFY_WEBHOOK_URL)" "Bearer $(fnox -c "$cfg" get PELWAY_NOTIFY_WEBHOOK_KEY)"
   done
   ```

   あわせて、テスト通知が Grok Bot に 1 件だけ届いたことを部屋で確かめる。
7. 退避を消す。消すまでは、古い値がディスクに残る。

   ```bash
   rm -f "$dir/fnox.toml.bak" "$dir/age.txt.bak"
   ```

同じ webhook をリポジトリの Secret にも登録しているときは、手順 5 の前に次の節の手順 1 も行う。

## リポジトリの Secret（`GROKBOT_WEBHOOK_URL`・`GROKBOT_WEBHOOK_AUTH`）

差し替えられるのはリポジトリの管理者。**新しい値の発行**は、共通の webhook の持ち主が前の節の手順 3 で行う。持ち主と管理者が別の人なら、持ち主に一時的に管理者の権限を付けるか、二人で同じ画面を使って持ち主が入力し、値をチャットで送らない。

1. **差し替え**: `GROKBOT_WEBHOOK_AUTH` には `Bearer ` を含むヘッダーの値全体を入れる（`agent-watch` の `PELWAY_NOTIFY_WEBHOOK_KEY` は `Bearer ` を含まない）。

   ```bash
   for name in GROKBOT_WEBHOOK_URL GROKBOT_WEBHOOK_AUTH; do
     read -rsp "$name: " value && echo
     printf '%s' "$value" | gh secret set "$name" -R hatai/Pelway
   done; unset value
   ```

2. 新しい値で届くことを、手動実行のテスト通知で確かめる。実行が終わってから 2 つ目のコマンドを打つ。

   ```bash
   gh workflow run notify-grokbot.yml -R hatai/Pelway
   gh run view -R hatai/Pelway --log "$(gh run list -R hatai/Pelway -w notify-grokbot.yml -e workflow_dispatch -L 1 --json databaseId --jq '.[0].databaseId')" | grep 'HTTP status'
   ```

   `Grok Bot notification delivered. HTTP status: 2xx` と出れば届いている。送信に失敗してもジョブは成功で終わるので、ジョブの色では判断しない。
3. 古い webhook を、持ち主の bot が消す。
4. **古い値が無効になったことの確認**: GitHub の Secret は登録した後に読み出せない。持ち主が、手元に残る古い値で確かめる。

   ```bash
   read -rsp 'URL: ' url && echo; read -rsp 'Authorization: ' auth && echo
   webhook_status "$url" "$auth"; unset url auth
   ```

   古い値がどこにも残っていないときは、古いルーティンが消えていることを持ち主の画面で確かめ、「古い値では試していない」と記録する。

## GitHub App の秘密鍵

App の設定画面を開ける、App の持ち主が行う。鍵の名前は App ごとに違う。

| App | fnox 設定 | provider | App ID の名前 | 秘密鍵の名前 |
|---|---|---|---|---|
| `pelway-dev` | `~/.config/pelway-agent/fnox.toml` | `age` | `PELWAY_DEV_APP_ID` | `PELWAY_DEV_APP_KEY` |
| `pelway-review` | `~/.config/pelway-agent-review/fnox.toml` | `review_age` | `PELWAY_REVIEW_APP_ID` | `PELWAY_REVIEW_APP_KEY` |
| `pelway-qa` | `~/.config/pelway-agent-qa/fnox.toml` | `qa_age` | `PELWAY_QA_APP_ID` | `PELWAY_QA_PRIVATE_KEY` |

1. 漏れた疑いがあるときは、最初に App のインストールを一時停止する（リポジトリの持ち主の Settings → Applications → 対象の App → Suspend）。鍵を消しても、発行済みのトークンは最長 1 時間使えるため。
2. **新しい値の発行**: App の設定画面で新しい秘密鍵を作り、`.pem` を受け取る。鍵が 1 本だけのときは古い鍵を消せないので、必ず先に作る（[GitHub の説明](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/managing-private-keys-for-github-apps)）。
3. **差し替え**: 表の値を入れて実行する。

   ```bash
   cfg=~/.config/pelway-agent/fnox.toml provider=age id=PELWAY_DEV_APP_ID key=PELWAY_DEV_APP_KEY
   pem=<受け取った .pem のパス>
   cp -p "$cfg" "$cfg.bak"
   fnox -c "$cfg" set --provider "$provider" "$key" <"$pem" >/dev/null
   app_key_status "$cfg" "$id" "$key"
   ```

   200 が出たら、手順 4 のコマンドで新しい鍵の指紋を出し（`$cfg.bak` を `$cfg` に替える）、だれに渡した鍵かと一緒に App の持ち主が手元に控える。GitHub の画面には鍵の持ち主が出ないため。控えたら `.pem` を `rm` で消す。
4. App の設定画面で古い鍵を消す。どれが古い鍵かは、画面の SHA256 の指紋を次の出力と比べて決める。

   ```bash
   fnox -c "$cfg.bak" get "$key" | openssl rsa -pubout -outform DER 2>/dev/null | openssl sha256 -binary | openssl base64
   ```

   抜けた人の鍵だけを消すときは、手順 2・3 を飛ばし、その人の鍵を手順 3 の控えの指紋で見分けて消す。確認は、抜けた人の古い鍵が手元に無いので、画面の一覧からその指紋が消えたことで行う。
5. **古い値が無効になったことの確認**: 1 行目が 200、2 行目が 401 になる。

   ```bash
   app_key_status "$cfg" "$id" "$key"
   app_key_status "$cfg.bak" "$id" "$key"
   ```

6. `rm -f "$cfg.bak"` で退避を消す。手順 1 で一時停止したときは、停止から 1 時間たった後に再開する。
