---
name: verify-pelway
description: "Internal role instructions. Do not invoke automatically. Use only when the exact skill name verify-pelway appears in the prompt."
---

# Pelway を実際に動かして確かめる

このスキルは役割別スキルである。プロンプトで名前を指されたときだけ使う。名前を指されたら `.agents/skills/verify-pelway/SKILL.md` を読んで適用する。Skill ツールで起動できない、または一覧に見えないランタイムでも、このファイルを読んで適用することが呼び出しの契約である。

レビュー担当（review-pr）はこのスキルを使わない。レビュー担当が名前を指された場合でも、PR のコードを実行しない決まりを優先し、ビルド・起動の手順には進まない。

デモの流れ（チャットで人と AI が案を出し合い、決まった内容からメールの下書きを作る）を、利用者と同じ HTTP の道筋で動かし、証拠を残して合否を出す。機械の部分はこのファイルと同じ場所の `verify-run` が 1 回の run で受け持つ。

駆動面の骨格は次の 3 文書に置く。client-ui の駆動方式や証拠形式を変えるときは、実装の前に該当する文書を読む。

- コマンド面（`launch` / `doctor` / `drive` / `prove` / `cleanup`）: `references/command-surface.md`
- 証拠形式: `references/evidence-format.md`
- スキップ報告: `references/skip-reporting.md`

これらは将来の駆動実装が従う契約である。現在実行できる入口は `verify-run` だけで、独立した `launch`・`drive`・`prove`・`cleanup` コマンドはまだ無い。Electron/CDP の可否と駆動方式の推奨は `docs/research/verify-pelway-driving.md` に記録し、最終的な方式選択は hatai の決定を待つ。

`verify-run` の今の動きの詳細は、次の 3 文書に置く。各章に書いた場面で読む。場面に当たったのに読めないときは、推測で補わず、読めなかったパスを報告して止まる。

- 起動と環境チェック（1 章・2 章）: `references/launch.md`
- run の証拠（4 章）: `references/run-evidence.md`
- 後片付け（5 章）: `references/cleanup.md`

```bash
.agents/skills/verify-pelway/verify-run --feature decision   --label <Issue 番号など>
.agents/skills/verify-pelway/verify-run --feature mail-draft --label <Issue 番号など>
```

- `--feature` は `features/README.md` の表の `verify-run --feature` の列の値（`decision`・`mail-draft`）。機能のファイル名（`channel-messages` など）は受け付けない（終了コード 2）。省略すると `decision`。
- 証拠の置き場は、共有 git dir（`git rev-parse --path-format=absolute --git-common-dir`）の `pelway/evidence/<label>-<sha>/<run-id>/`。実装役も QA もここに揃える（Issue #568 なら `--label 568` で `pelway/evidence/568-<sha>/`）。`~/.local/state` と `/tmp` は使わない。共有 git dir の `pelway/` は、作業ツリーの外に書かない決まり（skill `implement-issue`）の例外としてこの機能が使う置き場（Issue #568 で証拠とロックの置き場として決めた。`docs/superpowers/specs/agent-team.md` が巡回の状態 patrol-state.json の置き場に認めているのと同じ階層。agent-team.md がこの置き場を認める文は無い）。ビルド先のロック（`<ビルド先>/.verify-pelway.lock`）も作業ツリーの外に書きうる同じ例外（mbx の managed target や `CARGO_TARGET_DIR` の下）。`--evidence-root` で変えられるが、作業ツリーの中（共有 git dir を除く）は拒否する（終了コード 2）。作業ツリーのロックも `pelway/locks/` に置く（ビルド先のロックは、clone 間で共有されるビルド先そのものの中に置く。1 章）。
- 終了コード: 0 = 全段 PASS、1 = どこかが FAIL か、未対応・道具が無い（`summary.txt` か標準エラーに理由）、2 = 引数の誤りか、run を始められない（証拠・ロックの置き場、git の確認。証拠のディレクトリを作る前の失敗では `summary.txt` は残らない）。
- run は前景の 1 コマンドで終わる。サーバーを run の外で動かし続けない（`nohup`・`setsid`・`systemd-run` を使わない。pitchfork にも登録しない）。

前提（run の前に 1 回。WSL（Ubuntu）で通す。コンテナは使わない）:

1. `mise trust`（中身を信頼できると確かめた checkout・worktree で、まだ mise に登録していないときだけ行う。ユーザーの mise 状態を書き換えるため。登録済みなら飛ばす）→ `mise install --locked` → `mise run fetch`（crates.io に接続する準備。run 本体は `--offline --locked`）
2. 道具（`docs/agents/skill-helpers.md` はヘルパーの依存を bash・POSIX の標準コマンド・git・jq・gh に限るが、`verify-run` はアプリを起動して観察するヘルパーで、Issue #568 の開発基盤の点検観点 2 が指定した道具を使うため、その範囲を超える）: `git`・`mise`・`rustup`・`jq`・`ss`（iproute2）・`pgrep`/`ps`（procps）・`sha256sum`・`realpath`・`readlink`・`comm`・`timeout`・`/proc`・bash の `/dev/tcp`。欠けていれば `verify-run` は「失敗（道具が無い）」で止まる。勝手に入れない。使った版は `tools.txt` に残る。
3. `fnox exec` の下で動かさない。`verify-run` は自分の環境に fnox の秘密の変数があると止まる。
4. Linux 以外（macOS など）では `verify-run` は「未対応（理由）」で終了コード 1 になる（`/proc`・`ss` が無い）。Mac での手順は未検証で、置き換え先は `lsof -p`・`lsof -iTCP -a -p <pid>`・`shasum -a 256`。
5. 証拠・ロックの置き場とビルド先の各ディレクトリが、自分の持ち物でグループ・ほかが書けないこと（証拠は既定で共有 git dir の `pelway/evidence/`、`--evidence-root` で変えられる。厳しい条件の対象は、指定した置き場からその下の `<label>-<sha>/<run-id>/`・`steps/` までの階層と、ロックの `pelway/`・`pelway/locks`、ビルド先そのもの）。その上の階層は自分か root の持ち物で、グループ・ほかが書けるものは sticky（`/tmp` の 1777 など）に限る（`dir_chain_safe` がこの規則で確かめる。umask 002 などでグループが書ける `target` や clone した共有 git dir では run が止まる）。見えない環境では、証拠・ロックの置き場の検査に合わないとき run は終了コード 2 で、ビルド先の検査に合わないとき終了コード 1（FAIL）で止まる（ロックの置き場は変えられないので、`--evidence-root` では避けられない）。検査は緩めず、その環境では証拠になる run は取れないと報告する。名前空間（bwrap など）で見え方を変えた環境での run は、検査が見せられた見え方を確かめただけになることを明記する。その run は、名前空間の中で完結する検査（プロセス・環境・開いているファイル・HTTP の道筋・ロックの競合）は証拠に数え、外側の実ファイルシステムの所有権・共有者の有無についての検査は証拠に数えない（未検証として明記する）。

守ること:

- AI は台本モードだけで動かす。`PELWAY_LLM_API_KEY`・`PELWAY_LLM_CUSTOM_BASE_URL`・`PELWAY_LLM_BASE_URL` は設定しないし、参照もしない（`verify-run` は起動の前に、自分の環境にこれらと fnox の秘密が無いことを記録する）。`crates/pelway-runner/tests/real_llm.rs` は使わない。`PELWAY_MAIL_SEND_ENABLED` と `PELWAY_MAIL_API_TOKEN` も設定しない（承認しても疑似送信になる）。外部への実 I/O（AI・メール）と費用は発生させない。
- テスト用データは `DataStore::new_demo_seeded` の合成 seed だけ。実在の人・会社・アドレスは足さない。
- ログと証拠に、投稿の本文や秘密を出さない（`verify-run` は証拠の `body`・`question` を長さだけ残して伏せる）。

各章の「失敗」に当たったら、その run の合否は FAIL。通すために確かめ方を弱めない（待ち時間を延ばす、段を飛ばす、`--allow-dirty` の run を証拠に使う、など）。前提が足りない流れは `features/<名前>.md` の `Gotchas` に理由を書き、「失敗（理由）」として報告する。

## 1. 起動

run を始める前、起動で止まったとき、二重起動の拒否を確かめるとき（QA）は、`references/launch.md` の「1. 起動」を読む。

- 依存の取得: `mise run fetch`（初回だけ）。
- 二重起動の確認: ビルドの前に、作業ツリーのロックとビルド先のロックを取る。取れなければ FAIL で止まる。同じ target の下の `demo-serve` が動いていれば、触らずに FAIL で止まる（止めるかは人が決める）。
- ビルドと起動: `verify-run` がオフラインでビルドした `demo-serve` を、環境変数を清めた子として起動する。
- 空のデータから使える状態まで: テスト用データは起動時のデモ seed だけ。
- 使える合図: ready 行、2 章の環境チェック、seed の HTTP での読み取りがすべてそろうこと。ポートが開いただけでは合図にしない。
- クライアント: 失敗（依存機能が未完成）。

失敗: クライアントは常に失敗（依存機能が未完成）。道具が無い。同じ target の `demo-serve` が動いている、またはロックが取れない。ビルドが通らない（`build.log`）。5 秒以内に ready 行が出ない、または ready 行の `pid` が起動した子と違う。seed のチャンネル・メンバーの ID・件数が違う（テスト用データが無い）。

## 2. 環境チェック

`verify-run` の `env_check` が、読み取りだけで「このインスタンスを動かしてよいか」に答え、`env-check.txt` に残す。見るのは、プロセス、ビルドと sha、ポート、環境、台本モード、認証、二重起動・共有インスタンスの 7 項目で、項目ごとの条件は `references/launch.md` の「2. 環境チェック」にある。`NG:` の行を読むとき、合否の根拠を確かめるとき、台本モードの根拠を報告するときに読む。下の「上のどれか」は、この 7 項目の条件を指す。

- 未コミットの変更があれば起動前に FAIL。`--allow-dirty` は手元の試しだけに使い、その run は証拠にしない。
- ポートの照合を通るまで HTTP は送らない。接続先は自分の ready 行の `addr` だけで、ほかのポートのインスタンスには要求を送らない。
- 環境は変数の名前の有無だけを見て、値は残さない。

失敗: 上のどれか 1 つでも合わない。環境の中身の照合は `env-check.txt` の `NG:` 行で、git の確認や起動の前の見直しなど run を始められない失敗は終了コード 2（証拠のディレクトリを作る前なら `summary.txt` も残らない）か `summary.txt` の FAIL 行で出る。別のインスタンスだった場合も同じ。

## 3. 操作

デモの流れを利用者と同じ HTTP の経路で動かす（手がかりは API の経路と合成ヘッダー。経路の定数は `crates/pelway-contract` の `CHANNEL_MESSAGES_PATH`・`DECISIONS_PATH`・`DECIDE_PATH`）。テスト専用の経路や、内部の値を直接書き換えることはしない。機能ごとの経路・手順・既知の失敗は `features/` にある。`verify-run` が送る要求は次の順:

1. （1 章の使える合図）seed の一覧と過去の発言を HTTP で読む（`steps/NN-seed-channels`・`NN-seed-messages`）
2. `POST /v1/channels/ch-demo-anken-b/messages`（田中）`{"client_msg_id": "cm-verify-<run_id>", "body": "@ハル 納期延長の案を2つ作って <canary>", "thread_root": null}` — 200 と `message_id`。`<canary>` は `scripts/demo-check/canaries.txt` の `PELWAY_CANARY_BODY_7f3a`
3. 2 と同じ要求の再送 — 200 と同じ `message_id`
4. `GET /v1/workspaces/ws-demo-01/decisions?actor=m-yamamoto` を 10 秒の期限まで 1 秒ごとに繰り返す（各要求の受信には別の時間制限があるため、期限の判定は要求の合間）— `request_message_id` が 2 の投稿の判断待ちが 1 件だけ。案A・案B が台本の合成応答（「納期を2週間延ばす案」「範囲を絞って納期を守る案」）
5. `GET /v1/channels/ch-demo-anken-b/messages?actor=m-tanaka&after_seq=<2 の seq - 1>` — 依頼の投稿が 1 件だけ（再送で重複しない）、ハルの投稿に `案A: ...` と `案B: ...` があり、フォールバックの進捗行（「台本の応答で進めます」）が無い
6. `POST /v1/decisions/<decision_id>/decide`（山本）`{"decision_id", "version", "option_id": "a"}` — 200 と `selected.option_id == "a"`、`selected.body` が台本の案A
7. 6 の要求（確定前の `version`）をそのまま再送 — 応答を受け取れなかった利用者の送り直しと同じ。200 で 6 と同じ結果（確定した決定を 1 件読む GET は無いので、保存された選択 a と案A の本文はこの応答で読み直す）
8. 確定後の `version` で `option_id: "b"` — 409 `already_decided`
9. 決定後の状態の取り直し: `GET .../decisions?actor=m-yamamoto`（確定した決定が無い）と `GET .../messages?actor=m-tanaka&after_seq=0`（依頼の投稿が 1 件だけ保存されている）
10. （`mail-draft` だけ）6 の前に `GET .../inbox?actor=m-yamamoto` で承認カードが無いことを見る。9 の後に 10 秒待ち、5 の最後の seq より後のハルの投稿に選んだ案A の本文があること、判断待ちに承認カードが 1 枚だけ出ること、`GET /v1/approvals/<card_id>?actor=m-yamamoto` で読み直したカードが送信承認待ち・版 1 で、本文に案A があることを確かめる

既存テストで同じ道筋を確かめるときは `mise exec -- cargo test -p pelway-http --locked --offline --test runner_mention --test decisions --test channels`（フェイクの LLM。実提供元には接続しない）。テストは run の証拠の代わりにならない。

失敗: 要求が期待と違う状態コード・接続できない、10 秒で判断待ちが現れない、案が台本と違う、再送で投稿・判断待ちが増える、再決定の結果が変わる、別の選択への変更が通る、期待した投稿・状態が API に出ない。

## 4. 証拠

証拠の中身を読むとき、合否の根拠を確かめるとき、証拠の段で FAIL になったときは、`references/run-evidence.md` を読む。

- 置き場: `<共有 git dir>/pelway/evidence/<label>-<HEAD の sha>/<UTC 時刻>-<feature>-<run の PID>/`。
- 中身: 段ごとの合否と verdict は `summary.txt`、要求と応答は `steps/`、通信の観察は `network.txt`、照合は `SHA256SUMS`。
- 成功の基準: 利用者の道筋だけで動かし、操作と結果の両方を残し、副作用を API で読み直し、外に出ていないことを観察で確かめ、証拠に本文の canary と禁止語が出ていないこと。スナップショットの間の接続などの観察の限界は、合格の行にも書く。
- 報告には `summary.txt` の全行と、最後に出る `evidence=<パス>`・`evidence_sha256=<SHA256SUMS の sha256>` を貼る。PR・Issue など公開する場所に貼るときは、絶対パスのうち共有 git dir を `<git-common-dir>`、ホームのディレクトリを `~` に置き換える（利用者名などを出さない）。`env-check.txt`・`tools.txt` を貼るときも同じ。

失敗: `summary.txt` に `FAIL` 行がある。要求の `.req`・`.resp` に欠けか書き込みの失敗がある。`ss` の取得か `network.txt` への記録に失敗した回がある（要求ごと・定期観察のどちらでも。最後の集計行が書けなかった場合も含む）、または定期観察が意図しない終了をした。定期観察は、証拠の中の印ファイル（`.sampler-stop`）が置かれた後に届いた SIGTERM にだけ終了コード 4 で応える（印の無い SIGTERM には 5）。印を置けなかった・停止の要求を送れなかった（確認の後・送信の前に消えた場合を含む）ときも FAIL。loopback 以外との接続か DB 宛ての接続が 1 件でもある、または観察が 0 行。`proc-fd.txt` に、この run の標準出力・標準エラーのファイル、`/dev/null`、パイプ、`anon_inode:*`、TCP・UDP と確かめられたソケット以外のものがある、または fd の一覧（`/proc/<pid>/fd`）を取れない・空・リンク先を読めない（子が先に終わった場合を含む）。demo-check の canary か leak-phrases が exit 0 以外。

## 5. 後片付け

- `verify-run` の終了時（成功・失敗・中断のどれでも）に、この run が起動した PID だけを止める。まず子の標準入力を閉じ（子は EOF で終わる）、5 秒で終わらなければ SIGTERM、さらに 5 秒で終わらなければ SIGKILL。シグナルを送る前に毎回 `/proc/<pid>/exe` がこの run のバイナリであることを確かめる。プロセス名では kill しない。経過は `cleanup.txt`。
- 残ったロックは、持ち主の pid が無いことを人が確かめてから外す。外す前、生き残りの確認で FAIL になったとき、run が中断したときは、`references/cleanup.md` を読む。
- 証拠は消さない。後片付けの後に `(cd <evidence> && sha256sum -c SHA256SUMS)` がすべて `OK` であることを確かめる。
- 中断でも後片付けは動く。run が最後まで進まなければ、記録した段が全部 PASS でも verdict は FAIL になる。

失敗: run が最後まで進まなかった（中断）。`cleanup.txt` が `NG:`（PID が残っている、exe が違うので送らなかった、ロック `<path>` を外せない）。前にあったほかのプロセスが消えている。`sha256sum -c` に `OK` 以外がある。
