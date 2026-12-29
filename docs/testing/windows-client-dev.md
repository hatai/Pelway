# Windows で開発版を動かす手順と確認項目

デモ機の Windows で、開発版の Electron とデモサーバーを `mise run client:dev` で動かし、友人デモの前に人が確かめるための手順。Windows ネイティブで動かす。署名付きの配布物は使わない。

起動、接続先、ポート、ユーザーデータの仕組みは [client/README.md](../../client/README.md) にある。

## まっさらな状態から起動する

PowerShell で行う。空き容量は、Visual Studio Build Tools の分を除いて 10 GB を見込む。

### 1. 道具を入れる

```powershell
winget install --id Git.Git -e
winget install --id jdx.mise -e
winget install --id Microsoft.VisualStudio.2022.BuildTools -e --override "--wait --passive --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"
```

- 3 つ目は、Rust がリンクに使う MSVC と Windows SDK を入れる。「C++ によるデスクトップ開発」の入った Visual Studio か Build Tools が既にあれば要らない。
- Node・bun・Rust は個別に入れない。版は `mise.toml` が決め、次の手順で mise が入れる。
- 終わったら PowerShell を開き直し、`git --version` と `mise --version` が動くことを確かめる。mise が `mise.toml` の `min_version` より古いと言われたら、`winget upgrade jdx.mise` で上げる。winget の版は公式のリリースより遅れることがある。

### 2. リポジトリを取ってくる

```powershell
git clone -c core.autocrlf=false https://github.com/hatai/Pelway.git
cd Pelway
mise trust
```

`core.autocrlf=false` は、改行を CRLF に変えずに取り出すための指定である。

### 3. 依存を入れる

```powershell
mise install
mise run client:bootstrap
```

- `mise install` は、Node・bun・Rust を含む `mise.toml` の道具を入れる。`mise lock` で始まる行が続けて出るのは、エラーではない。
- `Blocked 1 postinstall` と出てもよい。Electron の本体は、次の `client:dev` が取ってくる。

### 4. 起動する

```powershell
$env:PELWAY_UI_LOCALE = "ja"
mise run client:dev
```

- 初回は Electron の本体の取得とサーバーのビルドがあるので、窓が出るまで数分かかる。デモの当日より前に、1 回起動しておく。
- `mbx[warning]` で始まる行は、ビルドのキャッシュを使えなかったという警告で、起動は続く。
- サーバーが立つと `pelway-demo-server ready` で始まる行が出る。その行の `llm=` は、実際の LLM につなぐなら `live`、固定の応答を返す台本モードなら `script` になる。キーの渡し方は [dev-environment.md の「デモの LLM 接続」](../dev-environment.md#デモの-llm-接続330)。
- 台本モードの間は、画面の左上に「デモ・模擬応答」と並んで「台本モード」と出る。`llm=live` のときに「台本モード」が出ていれば不合格にする。
- 同じ行の `mail=` が `simulated` であることを確かめる。`live` のときは、承認すると本物のメールが出る。
- 同じ行の `store=` が `memory` であることを確かめる。`postgres` のときは会話とカードがデータベースに残り、起動し直しても初期状態に戻らない。止めて `Remove-Item Env:PELWAY_DEMO_DATABASE_URL` を実行してから起動し直す。
- 同じ行の `pid=` の番号を控える。終了の確認（項目 8）で使う。

### 5. 止める

窓を閉じるか、起動した PowerShell で Ctrl+C を押す。どちらでも止まらないときは、別の PowerShell で同じフォルダーに入り、`mise run client:stop` を実行する。

`store=memory` で起動したサーバーは、止めると会話とカードを失い、次は初期状態で立つ。リハーサルをやり直すときは、起動し直す。

### 台本モードに切り替える

LLM につながらない、返事が遅いなどで `llm=live` のデモを続けられないときは、固定の応答に切り替える。モードは起動時に決まるので、止めてから起動し直す。

```powershell
$env:PELWAY_LLM_MODE = "script"
mise run client:dev
```

起動の行が `llm=script` になり、画面の左上に「台本モード」と出ることを確かめる。`store=memory` では会話とカードが初期状態に戻るので、台本は 1 段目からやり直す。LLM に戻すときは、`Remove-Item Env:PELWAY_LLM_MODE` を実行してから起動し直す。

1 回の呼び出しが失敗しただけなら、切り替えなくても、ハルが「台本の応答で進めます」と投稿して先へ進む。このときは「台本モード」とは出ない。

## 実機での確認項目

上から順に行い、結果を下の「記録」の形で [#535](https://github.com/hatai/Pelway/issues/535) のコメントに残す。入力するのは合成データだけにする。

| # | 確かめること | 操作 | 合格の条件 |
|---|---|---|---|
| 1 | 起動 | 手順 4 を行う | Electron の窓が開く |
| 2 | サーバーにつながる | 窓を見る | 「案件B」の会話が出て、「つながっていません」が出ていない。左上に「デモ・模擬応答」の印が出ている。右の「情報」に、参加者が人と AI Bot に分かれて出ている。画面が狭くて左右の列が出ていないときは、上の「サイドバー」「情報」で出す |
| 3 | 日本語入力（変換の確定） | 入力欄で Microsoft IME をオンにし、`のうきえんちょう` と打って Space で変換し、Enter で確定する | 確定した文字が入力欄に残り、投稿されない |
| 4 | 日本語入力（送信） | 3 に続けて、もう一度 Enter を押す | 1 回だけ投稿され、入力欄が空になる |
| 5 | 日本語入力（変換しない確定） | ひらがなを打ち、変換せずに Enter を押す | 投稿されない |
| 6 | 表示ユーザーの切り替え | 左の列で田中から山本に切り替えて投稿し、田中に戻す | 「山本として表示」に変わり、投稿の名義が山本になる。田中に戻しても会話が残っている |
| 7 | 台本 | 下の「台本を通す」を行う | 8 つの段がすべて合格する |
| 8 | 終了 | 窓を閉じる | PowerShell の `client:dev` が終わり、`Get-Process -Id <控えた pid>` がプロセスを見つけない |

### 台本を通す

人が通す前に、同じ流れが壊れていないことを試験で確かめる。画面は使わず、LLM は固定の応答に替わるので、キーも要らない。不合格のときは、リハーサルを始めずに直す。

```powershell
mise exec -- cargo test -p pelway-http --locked --test runner_mention demo_script_runs_over_http_from_request_to_handover
```

`1 passed` と出れば合格である。`0 passed` は、試験が 1 件も動いていないので合格にしない。

合格したら `client:dev` を起動し直し、初期状態に戻す。起動の行が `store=memory` と `mail=simulated` であることをもう一度確かめ、新しい `pid=` を控える。

| 段 | 操作 | 合格の条件 |
|---|---|---|
| 1. 依頼の投稿 | 田中として、入力欄の下の候補 `@ハル 納期延長の案を2つ作って` を押し、投稿する | 投稿が会話に出て、ハルが受け付けの返事をする |
| 2. A/B 案の生成 | 待つ | ハルの案 A と案 B が会話に出る |
| 3. 判断と決定 | 山本に切り替え、判断待ちの案 A を選ぶ | 案 A と決定者と時刻が出て、「今日」の件数が 1 減る |
| 4. メールの下書き | 待つ | 宛先・件名・本文の入った承認カードが、山本の画面に出る |
| 5. 承認の失効と再承認 | カードの「直す」を押し、本文を変えて「直した本文を保存」を押す | 直した本文が出て、「この版の再承認が要ります」と出る |
| 6. 疑似送信 | 「送る」を押す | 「疑似送信です。実際のメールは送っていません。」と出る |
| 7. 送信済み | カードを見る | 「✓ 送信済み・顧客回答待ち」と出る |
| 8. 担当変更と引き継ぎ欄 | 担当を別の人に変え、引き継ぎ欄を見る | 担当が変わり、引き継ぎの内容が読める |

見せる順の話し方と時間の目安、当日のチェックリスト、録画の手順は [friend-demo.md](friend-demo.md) にある。

引き継ぎ欄は、送信済みの承認カードのすぐ下に出る。担当を変えるボタンは今の担当にだけ出るので、田中に切り替えてから押す。HTTP で決定を進めて画面の代わりにしない。

### 外への接続を確かめる

台本を通す間に、外へメールが出ず、LLM の提供元以外（下の例外を除く）へつながらないことを確かめる。

**Linux と WSL** では、[`scripts/egress-count`](../../scripts/egress-count) が、サーバー、Electron とその子プロセスがつなごうとした回数を数える。`strace` が要る。台本モードで、`外向き 0 件` と出て、`scripts/egress-count` の終了コード（直後の `echo $?`）が 0 なら合格である。コマンドが失敗したときも件数は出るので、件数だけでは決めない。

```bash
scripts/egress-count -- mise exec -- cargo test -p pelway-http --locked --test runner_mention demo_script_runs_over_http_from_request_to_handover
PELWAY_LLM_MODE=script scripts/egress-count -- mise exec -- bun client/scripts/dev.ts   # 台本を通してから窓を閉じる
```

先に `mise run client:dev` を 1 回起動し、依存の取得とビルドを済ませておく。取得の通信も外向きに数えるためである。1 行目は、`1 passed` も出ていることを確かめる。

**Windows のリハーサル** では、別の PowerShell で次を動かしてから `client:dev` を起動し、台本を最後まで通して Ctrl+C で止める。新しい接続先が出るたびに 1 行ずつ表示する。

```powershell
$seen = @{}
while ($true) {
  $names = @{}
  Get-Process electron, pelway-demo-server, node, bun -ErrorAction SilentlyContinue |
    ForEach-Object { $names[[uint32]$_.Id] = $_.ProcessName }
  Get-NetTCPConnection -ErrorAction SilentlyContinue |
    Where-Object { $names.ContainsKey($_.OwningProcess) -and $_.RemoteAddress -notin '127.0.0.1', '::1', '0.0.0.0', '::' } |
    ForEach-Object {
      $line = "$($names[$_.OwningProcess]) $($_.RemoteAddress):$($_.RemotePort)"
      if (-not $seen[$line]) { $seen[$line] = $true; $line }
    }
  Start-Sleep -Milliseconds 200
}
```

- 台本モードでは 1 行も出ない。
- LLM につなぐときは、`pelway-demo-server` の行だけが出て、宛先は、次の例外を除いて `Resolve-DnsName api.z.ai` のアドレスに含まれる。z.ai に送るのは合成データだけにする。
- 例外は、Windows が z.ai の証明書の失効を認証局に確かめる通信だけで、`pelway-demo-server` から別のアドレスの 80 番への行として出ることがある（[#534 の決定](https://github.com/hatai/Pelway/issues/534#issuecomment-8190827529)）。出たらすぐ、次の 2 つを確かめ、ホスト名とアドレスを記録する。
  - z.ai の証明書の「機関情報アクセス」にある OCSP のホスト名が、`certutil -urlcache ocsp` の一覧にある。無ければ例外にせず、不合格にする。
  - `Resolve-DnsName <ホスト名>` に、出たアドレスが含まれる。含まれなければ「未確認」と記録する。
- `node` と `bun` は、同じ PC のほかの作業の分も出る。先に終わらせておく。
- 一定の間隔で見るので、すぐ切れた接続と UDP は出ない。漏れなく数えた結果は、Linux の側のものを使う。

出た行を、下の記録に書く。

### 記録

次の形で #535 にコメントする。画面を撮って添えるときは、キーやメールアドレスが写っていないことを確かめる。

```markdown
## Windows の実機での確認（#824）

- 日時:
- commit: （`git rev-parse HEAD` の出力）
- Windows の版: （`winver` の表示）
- サーバーの起動の行: （`pelway-demo-server ready` の行）
- 外への接続先: （「外への接続を確かめる」で出た行。無ければ「なし」）

| # | 結果（合格・不合格・未検証） | 気づいたこと・未検証の理由 |
|---|---|---|
| 1 | | |
| 2 | | |
| 3 | | |
| 4 | | |
| 5 | | |
| 6 | | |
| 7 | | |
| 8 | | |
```

不合格のときは、PowerShell の出力から分かるエラーの行と、直前の操作も書く。

## うまくいかないとき

| 症状 | すること |
|---|---|
| `link.exe` が見つからない | 手順 1 の Build Tools を入れ、PowerShell を開き直す |
| 「この worktree の開発版はもう動いています」と出る | `mise run client:stop` のあとで起動し直す |
| サーバーが待ち受けを始められない | 同じアドレスを使っているプロセスを止める。止められないときは、`Remove-Item Env:PELWAY_SERVER_URL -ErrorAction SilentlyContinue` と `$env:PELWAY_DEMO_BIND_ADDR = "127.0.0.1:9999"` を実行してから `mise run client:dev` で起動し直す |
| 窓に「つながっていません」が出続ける | PowerShell の出力でサーバーが終わっていないかを見て、`client:dev` を起動し直す |

## WSL で動かす場合の違い

- Electron の窓は WSLg が出す Linux の窓になる。Microsoft IME は使えないので、項目 3〜5 の代わりにならない。
- 環境変数は `PELWAY_UI_LOCALE=ja mise run client:dev` のように前に付ける。
- Windows 側のフォルダー（`/mnt/c` の下）に置いたリポジトリを、Windows と WSL の両方から使わない。`client/node_modules` の Electron と bun の本体が OS ごとに違う。
