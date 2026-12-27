# 後片付け

skill `verify-pelway` の 5 章で、残ったロックを外す前、生き残りの確認で FAIL になったとき、run が中断したときに読む。「N 章」「前提 N」「守ること」は `references/verify-run.md` の節を指す。各章の「失敗」の条件の正本は `references/verify-run.md` である。

## 5. 後片付け

- `verify-run` 自身が SIGKILL されたときは後片付けが動かないが、子の標準入力のパイプが閉じるので子も終わる。ロックは 2 か所に残りうる（作業ツリーのロックは `<共有 git dir>/pelway/locks/<id>`、ビルド先のロックは `<ビルド先>/.verify-pelway.lock`）。残ったロックは次の run（ビルド先のものは、そのビルド先を共有するすべての clone の run）を「ロックが取れない」で止める。持ち主の pid（`<ロック>/pid`）が無いことを人が確かめてから外す。
- 生き残りの確認: 起動の前と後片付けの後に、5 分以上動いている `demo-serve`・`pitchfork`・`pelway-agent-watch`・`t3-*`（プロセス名）と T3 本体（実行ファイル名が `t3` で、親が `t3` ではないもの。プロセス名は `node-MainThread` などになる。T3 本体がスレッドごとに起こして終える子の `t3 acp-mcp-bridge` などは比べない）の PID を取り（`survivors-before.txt`・`survivors-after.txt`）、前にあったものが後にもあることを確かめる。pitchfork の定期ジョブのように run の途中で自然に終わる短命なプロセスは比べない。一覧を取れなければ FAIL。起動の前に比べる対象が 1 つも無いときは、比べていないことを `NOTE` の行で `summary.txt` に残す（合否は変えない）。`pitchfork list` は前後とも `pitchfork-before.txt`・`pitchfork-after.txt` に必ず残す。`pitchfork list` は supervisor が止まっていると起動してしまうので、起動しない `pitchfork supervisor status` が成功したときだけ、自動起動を止めて（`PITCHFORK_SUPERVISOR_AUTO_START=false`）呼ぶ。`status` が失敗したとき（supervisor が動いていない、または照会に失敗した）は、その旨だけを書き、起動しない。
- 一時状態はサーバーのメモリだけ（本文を伏せる前の応答も、`verify-run` のメモリだけで扱いファイルに書かない）。証拠は消さない。
- 後片付けの後に、証拠が残っていることを確かめる: `(cd <evidence> && sha256sum -c SHA256SUMS)` がすべて `OK`。

- 中断（Ctrl-C・SIGTERM・コマンドの時間切れ）でも後片付けは動く。run が最後まで進まなかったときは、記録した段が全部 PASS でも `FAIL run が最後まで進まなかった（中断）` を書き、verdict は FAIL になる。
