# run の証拠

skill `verify-pelway` の 4 章で、証拠の中身を読むとき、合否の根拠を確かめるとき、証拠の段で FAIL になったときに読む。「N 章」「前提 N」「守ること」は `references/verify-run.md` の節を指す。各章の「失敗」の条件の正本は `references/verify-run.md` である。

## 4. 証拠

- 置き場: `<共有 git dir>/pelway/evidence/<label>-<HEAD の sha>/<UTC 時刻>-<feature>-<run の PID>/`。作業ツリーの外で、run ごと・sha ごとに分かれる。run のディレクトリは毎回新しく所有者だけの権限（700）で作り、既にあるとき・置き場の下のシンボリックリンクをたどって実体が置き場の外に出るとき・階層がほかの利用者に差し替えられるとき（置き場から下が自分の持ち物でない、またはグループ・ほかが書ける。置き場より上が自分か root の持ち物でない、または sticky でないのにグループ・ほかが書ける）は作らずに止まる（終了コード 2）。
- 中身: `summary.txt`（run_id・sha・dirty・allow_dirty・feature・段ごとの `PASS`/`FAIL`・verdict）、`steps/NN-<名前>.req` と `.resp`（送った要求と受け取った応答。NN は送った順で、判断待ちを待つ間は `decisions-pending` が複数並ぶ。`body`・`question` は `<redacted len=N>` に伏せる）、`env-check.txt`、`tools.txt`、`build.json`（cargo の報告）、`survivors-before.txt`・`survivors-after.txt`、`network.txt`（要求ごとと 0.1 秒ごとに `ss -tuanp` で取った、この PID と待ち受けのアドレスに関わる TCP・UDP の行と、最後の集計行）、`proc-fd.txt`（開いているファイル）、`server.stdout`・`server.stderr`、`build.log`、`cleanup.txt`、`demo-check.txt` と `demo-check-input/`（demo-check に渡した写し）、`SHA256SUMS`。
- 成功の基準:
  - 利用者の道筋（公開の HTTP 経路と合成ヘッダー）だけで動かす。テスト専用の setter・内部の状態を直接読む経路は使わない。
  - 操作（`.req`）と結果の状態（`.resp`）の両方を残す。送った要求それぞれに `.req` と `.resp` がそろい、書き込みの失敗が無いことを `証拠: 要求ごとの .req と .resp がそろっている` の段で確かめる。
  - 副作用を API で読み直す: 投稿が 1 件だけ保存されたこと、決定が確定して判断待ちから消えたこと、下書きが作られたこと（段 10）。保存はメモリだけなので、決定後の状態は HTTP で取り直したもの（段 9）を証拠にする。
  - 外に出ていないことを観察で確かめる: 要求ごとに `ss -tuanp` を取り、加えて seed の読み取りの後から操作の終わりまで、0.1 秒の待ちを挟んで取り続ける（TCP と UDP。この PID と待ち受けのアドレスに関わる行。0.1 秒は待ち時間で、取得とスケジューリングの時間が加わるので間隔の上限ではない）。`network.txt` の集計行が「取得の失敗 0 回、loopback 以外との接続 0 件、DB（:5432）宛て 0 件」で観察が 1 行以上。`ss` の取得そのものが失敗した回は、該当なしと区別して `# ss の取得に失敗` の行を残し、1 回でもあれば観察は未完了として FAIL。`proc-fd.txt` に開いているのは、標準出力・標準エラーのファイル、`/dev/null`、パイプ（標準入力など）、`anon_inode:*`（runner の tokio ランタイムなど）と、`ss -tuanpe` の `ino:` で TCP・UDP と確かめられたソケットだけ（それ以外のファイルか、確かめられないソケットがあれば FAIL）。`mise run demo-check` の合格だけでは足りない。観察はスナップショットなので、スナップショットの間に開いて閉じた接続、定期観察の外（起動から seed の読み取りまで、操作の後）の通信、TCP・UDP 以外の通信路は未検証（観察の限界。合格の行にもそう書く）。
  - 証拠のディレクトリとファイルは所有者だけが読める（`umask 077`）。証拠の写しが全部そろったときだけ demo-check を流す。`summary.txt` に書けなかった段は FAIL。最後の verdict は、`SHA256SUMS` を作って `sha256sum -c` で照合できたときだけ標準出力に出す。照合できなければ `summary.txt` の verdict を FAIL に書き換え、不完全な `SHA256SUMS` を消し、終了コード 1（最後の PASS を残さない）。
  - 後片付けの後に、run のログ・証拠の写しに対して `scripts/demo-check/canary.sh` と `leak-phrases.sh` を流し、どちらも exit 0（本文の canary と禁止語が証拠に出ていない）。渡すのは `DEMO_CHECK_ROOT`（写しの置き場）と PATH・HOME・`LC_ALL=C.UTF-8` だけで、呼び出し元の `DEMO_CHECK_*`（規則の置き場・追加の走査パス・受入モード）は引き継がない（リポジトリの規則と今回の証拠だけを見る）。
