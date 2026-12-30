# agent-watch（状態・受信箱・起こし判定の仕様）

AI 開発チームの見張り役 `agent-watch`（`crates/pelway-agent-watch`）の内部挙動の正本。起動・停止・`pitchfork` のコマンドと自動起動設定は [dev-environment.md](../dev-environment.md) の「pitchfork について」、通知 JSON の形は [notify-payloads.md](notify-payloads.md) を参照する。

## OTel の合図の並行測定（`shadow`）

T3 が出す OpenTelemetry（OTel）の記録を、スレッドが変わった合図として使えるかを測る。定期取得が見つけた変化ごとに、対応する合図が届いていたかをログに出す。通知・受信箱・起こし・状態ファイルは、`shadow` でも `off` でも同じである。設計は [agent-watch-otel-signal.md](../superpowers/specs/agent-watch-otel-signal.md)、始め方・集計・戻し方は [dev-environment.md](../dev-environment.md) の「pitchfork について」。

- 切り替え: `~/.config/pelway-agent-notify/agent-watch-signal` に `off` か `shadow` を書き、agent-watch を再起動する。ファイルが無ければ `off`。環境変数 `PELWAY_AGENT_WATCH_SIGNAL` があればファイルより優先する（テスト用）。使えない値や読めないファイルでは受信口を開かず、`SIGNAL disabled reason=<理由>` を出す。
- 受信口は自分の PC の中からの要求だけを受ける。開けなくても見張りは続ける。`--dry-run` では開かない。
- 要求の本文と属性には作業場所などが含まれるため、保存せず、ログにも出さない。ログに出すスレッド ID は、定期取得で見つけたものである。
- 認証は付けない。偽の合図で変わるのは比較の結果だけで、通知の中身は変わらないためである。同じ PC のプログラムが大量の要求を送れば、見張りのメモリを使わせることはできる。

| ログの行 | 意味 |
|---|---|
| `SIGNAL compare … matched=true lead_secs=<秒> ended_secs=<秒>` | 対応する合図があった。`lead_secs` は合図の受信から定期取得の検知までの時間で、合図のほうが遅ければ負になる。`ended_secs` は合図の終了時刻から `updatedAt` を引いた時間で、負なら途中の合図を数えた可能性がある |
| `SIGNAL compare … matched=false` | 対応する合図が無かった |
| `SIGNAL compare … excluded=<理由>` | 合図の有無を確かめられないため、比較から除いた |
| `SIGNAL silent` / `SIGNAL active silent_secs=<秒>` | 受信が途切れた / 戻った。`silent_secs` は途切れる前の最後の要求から戻るまでの時間 |
| `SIGNAL rejected status=<HTTP ステータス> count=<件数>` | 受け付けられない要求を拒否した。`count` は前にこの行を出してからの件数。間を空けてまとめて出すので（間隔は `compare.rs` の `REJECT_LOG_MS`）、拒否した時刻より遅れることがある。`silent` と一緒に出ていれば、T3 の送る形か宛先が受信口と合っていない可能性がある |

対応の条件、除く理由、待つ時間は `crates/pelway-agent-watch/src/compare.rs`、受け付ける要求は `crates/pelway-agent-watch/src/otlp.rs`、合図とみなす記録の名前は `crates/pelway-agent-watch/src/signal.rs` が決める。

## 状態ファイルと送信リトライ

- 状態ファイルは `$XDG_STATE_HOME/pelway/agent-watch.json`（未設定なら `~/.local/state/pelway/agent-watch.json`）。初回起動時は既存スレッドを記録するだけで通知しない。
- webhook の送信失敗時の扱い:
  - **恒久失敗（HTTP 400・404・413）**: 送り直さずに送信待ち列から外し、`mode=send-dropped http=<コード>` をログに出す（期限が残っていれば同じ周回で次を送る）。外した通知も指揮役の受信箱には書く。
  - **再試行可能な失敗（その他の HTTP ステータス・接続失敗・秘密が無い・期限打ち切り）**: 列に残してその周回の送信を止め、次回まで間隔を空ける（`outbox retry_after=<秒>s`）。間隔は 30 秒から失敗ごとに倍増し上限 15 分、成功で 30 秒に戻す。間隔と次回時刻は状態ファイルに永続化する。
- **1 周の送信期限**: 送信開始から 40 秒。`fnox`（1 件につき URL と鍵の 2 回、各上限 30 秒）・curl（各上限 10 秒、`--connect-timeout 2 --max-time 10`、2 秒おきに最大 2 回再試行）・待機をすべて期限内で行い、残りが 1 ミリ秒未満なら起動しない。期限切れの通知は列に残し `mode=send-failed reason=deadline` を出す。1 周の知らせの送信は列の長さによらず 45 秒以内に収まる（heartbeat は別の期限で送る）。
- **heartbeat**: 見張りが動いていることの知らせ。周回の後と、スレッドの詳細や CI の結果を 1 件ずつ読む途中で、予定が来ていれば webhook に送る（`Watcher::heartbeat`。周回が固まったときは heartbeat も止まるように、別のスレッドでは送らない）。遅れて送っても、次の予定は元の予定から数える。一覧を読めなかった周回（`skip cycle`）や、列が送り直しの間隔を空けている周回でも送る。列・受信箱・状態ファイルには残さず、送れなければ送り直さずに `event=heartbeat mode=send-failed reason=<理由>` を 1 行出して次の間隔まで待つ。間隔は環境変数 `PELWAY_AGENT_WATCH_HEARTBEAT_SECS` で変えられる（`off` は送らない。試験用で、常駐では設定しない）。`--dry-run` では送らない。
- **webhook の秘密**: 既定 `~/.config/pelway-agent-notify/fnox.toml`（環境変数 `PELWAY_NOTIFY_FNOX_CONFIG` の絶対パスで上書き可。空文字・相対パスは既定へ戻さず `mode=not-sent reason=no-secret` として列に残す）。キー名は `PELWAY_NOTIFY_WEBHOOK_URL`・`PELWAY_NOTIFY_WEBHOOK_KEY`。値は通知専用 age 鍵（既定 `~/.config/pelway-agent-notify/age.txt`）で暗号化する。

## 起動元制約と単一実行

- 起動してよいのは本体 checkout だけ。worktree から起動された場合は `git rev-parse --git-dir` と `--git-common-dir` の差で検出し、理由を 1 行ログに出して終了コード 0 で終わる。
- `--project` が起動元 checkout の toplevel と一致しない場合も同じく理由を 1 行出して終了コード 0 で終わる。
- 状態ディレクトリの `agent-watch.lock`（0600）を `flock` で排他取得し、取得できなければ理由を 1 行出して終了コード 0 で終わる。拒否ログにはパスの種類だけを書き、中身や環境変数は出さない。

## 指揮役の受信箱（`conductor-inbox.jsonl`）

- 知らせ（heartbeat を除く）を出すたびに、webhook と同じ JSON を共有 git dir の `pelway/conductor-inbox.jsonl` に 1 行ずつ追記する（形は [notify-payloads.md](notify-payloads.md) の「指揮役の受信箱」）。
- 追記失敗時も webhook 送信と見張りは継続し、失敗した知らせは `inbox_pending`（上限 100 件、超過時は古い順に破棄）に残して次回周回で新着より先に書き直す。更新前の状態ファイルに `inbox_pending` が無い場合は初回周回で送信待ち列の写しも書き直す。
- **安全性チェック**: `pelway/` は見張りと同じユーザーのほかのプロセスからも書けるため、`pelway/` が symlink または非自分所有のディレクトリ、または受信箱が symlink・非通常ファイル（FIFO 等）・非自分所有・ハードリンク 2 本以上・所有者以外の権限ありの場合は書かない（`O_NOFOLLOW`・`O_NONBLOCK` で開いた fd を検査）。
- 前回追記が途中で切れて改行の無い断片が残っていたら、追記前に改行で閉じる。
- 受信箱が 256 MiB を超えていたら書かず・数えず・起こさず、`inbox append failed: inbox is too large` を出す。
- `patrol-state.json` は種類・所有者・リンク数を同様に確かめ（権限は見ない）、書き込み手順 `scripts/patrol-state-update` と同じ上限を超えるものは読まない（`WAKE skipped reason=patrol-state-too-large`）。

## 起こし判定（wake）

追記後、次の順で指揮役スレッドを起こすかを判定する（ログに出るのは最初に当たった理由だけ）。

1. 登録ファイル確認
2. 知らせの分類（`own-event` / `repeat-waiting` / `human-non-urgent`。`wake_pending` があるときは先へ進む）
3. `patrol-state.json` 確認
4. 既読位置の範囲確認
5. スレッド ID 形式確認
6. 最短間隔（cooldown）
7. 既読が進んだか
8. 読み終えたか

### 宛先登録ファイル

- 場所: `~/.config/pelway-agent-notify/conductor-thread-id`。毎回読み直す。`patrol-state.json` の `conductor_thread_id` は使わない。
- 守り: 置かない。同じ利用者の権限で動くエージェントは、このファイルを書き換えられる。書き換わると、意図しないスレッドが起こされて指揮役の巡回を始めることがある。起こしは決まった文だけを送るので、知らせの中身は漏れず、相手に新しい権限も渡らない。空、または無いスレッドの ID に変わると、指揮役が動いていても `scripts/conductor-watch.sh` が「いない」と判定し、時間内に決まらない `needs-decision` を定型コメント付きで `needs-human` に替える（条件は `docs/agents/grokbot-runbook.md` の `DECISION escalated` の説明）。これらの影響を hatai が受け入れている（#1476、#1511）。登録先は `--show-registration` で確かめる。
- 操作はホスト端末でインストール済みの `~/.local/bin/pelway-agent-watch` を使う（`--register '<スレッド ID>'`・`--unregister`・`--show-registration`）。スレッド ID は `t3 thread list --json` の `threadId` と一致する文字列を単一引用符で渡す。
- 値の制約: 先頭が `-` でなく、ASCII 英数字と `:`・`_`・`-`・`.`・`%` のみ、256 文字以下（違反時は `WAKE skipped reason=invalid-thread-id`、`--register` も拒否）。
- 登録先がディレクトリなら失敗、symlink・FIFO 等はたどらずに置換する。読み取り時も非通常ファイル・非自分所有は拒否する（`WAKE skipped reason=conductor-file-unreadable`）。ファイルが無ければ起こさない。
- `patrol-state.json` は `inbox_offset`（未指定時は 0）だけに使う。無い・壊れている・0 以上の整数でない場合は起こさず `WAKE skipped reason=patrol-state-unreadable` を出す。
- `patrol-state.json` を読めずに起こしを見送る周回が続いたら（回数は `src/watch.rs` の `PATROL_STATE_SKIPS_TO_NOTIFY`）、`stalled` の知らせを webhook と受信箱に 1 回出す。読めるようになるまで繰り返さず、直った後にまた続いたら改めて出す。起こし自体が止まっているので、指揮役はこの知らせでは起きず、webhook か定期巡回で気付く。

### 知らせの絞り込み

- **`own-event`**: その回の知らせの元がすべて登録された指揮役自身のスレッド（`thread_id` 完全一致）なら起こさない。
- **`human-non-urgent`**: `createdBy` が `agent` 以外（`user` 等）のスレッド由来の知らせで起こすのは `failed`・`waiting`・`stalled`、または `report` 行付きの `finished` のみ。自身の知らせを除いた残りがこれ以外だけなら起こさず受信箱にだけ残す（`inbox_pending_creators` にスレッドごとの `createdBy` を保持）。`createdBy` が無い・文字列でない場合は従来どおり起こす。
- **`repeat-waiting`**: 承認待ち（`waiting`）は `(thread_id, round)` の組ごとに最初の 1 件だけを起こしに数える（`wake_waiting_rounds` に保持。`round` が無い・0 のものは毎回数える）。

### 既読位置・最短間隔・書き換え検知

- 前回起こした時の `inbox_offset` を `last_wake_inbox_offset` に宛先と組で持ち、そこから進んでいなければ重ねて起こさない（`WAKE skipped reason=not-yet-read`）。
- 既読位置が受信箱の行数を超えている・行数が不確かな場合は起こさず `WAKE skipped reason=offset-out-of-range` を出す。
- **最短間隔**: 前回起こし送信完了から既定 300 秒（`PELWAY_AGENT_WATCH_WAKE_COOLDOWN_SECS`、0 以上の整数）は起こさず、`wake_pending`（起こすに足る最後の知らせの行番号）を立てて初回のみ `WAKE deferred reason=cooldown` を出す。`failed`・`stalled` も例外にしない。間隔経過後、新着が無くても 1 回起こして印を消す（すでに追いついていれば起こさず `WAKE skipped reason=already-read`）。
- **書き換え検知**: `inbox_lines` と `inbox_identity`（デバイス・inode・サイズ・mtime・ctime）を持ち、外部での切り詰め・書き換え・挿入を検知した場合は `inbox_rewritten` を立て、印の行番号を不明（最大値）にして既読による取り消しを抑止する。印の間に送った起こしの位置を `rewritten_wake_offset` に残し、その後に既読位置が進んだら印と基準を消す。
- 登録ファイルが無い・空のときは `wake_pending` を消す。前回起こし時刻（`last_wake_at`）が未来なら間隔は経過済みと扱う。

### 送信・タイムアウト・失敗時

- 送信文は固定で、`t3 thread send <スレッド> -`（本文は標準入力。知らせの中身は含めない）。
- `t3` 実行ファイルの解決順: `T3_BIN` → 稼働中 T3 サーバーの `/proc/<pid>/exe`（受け入れる条件は `crates/pelway-agent-watch/src/io.rs` の `find_server_t3`）→ PATH の `t3`。
- `run`・`wake` を通る外部コマンド（`t3`・`gh`・`git`・`hostname`）は `timeout -k 5 30` で包む。webhook 送信の `fnox`・curl は残り期限（`fnox` は 30 秒との短い方）で `timeout -s KILL` にする。
- 送信失敗時は `WAKE failed <理由>`（`exit=<コード>`・`exit=signal`・`spawn:`・`stdin:`・`wait:`）を 1 行残して送り直さず、`wake_pending` を消す（知らせは受信箱に残る）。
- 見張りと同じユーザーのほかのプロセスから `patrol-state.json` の `inbox_offset` が書き換えられても、送られるのは登録済みスレッドへの固定文（1 件あたり最大 1 回）に限られる。
