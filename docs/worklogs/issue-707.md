# Issue #707 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `pelway/` 自体が symlink に置き換えられると、conductor-watch がリンク先の `conductor-inbox.jsonl` を読み、外部に書かれた偽の `waiting-review`・`waiting-checks` を停止した実装スレッドの状態として信用する
  確かめ方: `bash scripts/tests/conductor-watch-stall.test.sh` の symlink 親ディレクトリの試験で、外部受信箱を置いても `PATROL #<N> waiting_on=conductor` が出ることを確認する
- 失敗の筋: 親ディレクトリの検査を外す・弱める変更で、PR #705 の `patrol-state.json` の保護が退行する
  確かめ方: `bash scripts/tests/conductor-watch-patrol-state.test.sh` の試験 14

## 失敗の筋（最終）

- 失敗の筋: `pelway/` 自体が symlink に置き換えられると、conductor-watch がリンク先の `conductor-inbox.jsonl` を読み、外部に書かれた偽の `waiting-review`・`waiting-checks` を停止した実装スレッドの状態として信用する
  確かめ方: `bash scripts/tests/conductor-watch-stall.test.sh` の試験 19
- 失敗の筋: 親ディレクトリの検査を外す・弱める変更で、PR #705 の `patrol-state.json` の保護が退行する
  確かめ方: `bash scripts/tests/conductor-watch-patrol-state.test.sh` の試験 14
- 外した筋: `patrol-state.json` の書き戻しが symlink 親ディレクトリの先に書かれる。PR #705 の共通書き込み手順が親ディレクトリを開き直して検証済みで、今回の差分はその経路を変えないため

## 実装者メモ（round 1）

対象 head: 72dd85a22a51f8155e21738e3aaa3c9373367c87

1. 詰まった箇所: scripts/tests/conductor-watch-stall.test.sh: 試験 18 が応答しない t3 モックを残すため、試験 19 の前に通常モックへ戻す必要があった。verify は /tmp の所有者検査と cargo-deny の advisory-db lock 競合で一度落ち、worktree 内の TMPDIR は hk の走査対象になったため、`/mnt/pelway-tmp` を TMPDIR にし、cargo-deny の advisory-db lock 競合を避けるため advisory-dbs を写した一時 CARGO_HOME でやり直した。
2. 曖昧だった文: 「`pelway/` が symlink のとき、conductor-watch はリンク先の `conductor-inbox.jsonl` の行を止まり判定に使わず、停止した実装スレッドのある Issue について `PATROL #<N> waiting_on=conductor` を出力する」（Issue #707「受け入れ条件」）
3. 仮定と解釈: 親ディレクトリが無効な巡回では補助記録に書き戻せないため、この条件は状態ファイルではなく watch.log の `PATROL` 行で確かめると解釈した。`pelway/` より上の要素は Issue の対象外どおり触らない。
4. 足りなかった情報・検証手段: 他人所有の受信箱の試験は sudo -n も unshare も使えず skip になり、この環境では所有者条件の実効確認はできなかった。
5. 改善案: `scripts/tests/conductor-watch-stall.test.sh`の「試験 18」に「通常の t3 モックを作る処理を helper に分ける」と足すと、後続試験がモックの復帰を忘れにくい。

使ったスキル: implement-issue, write-issue, .agents/skills/tdd, triage（`.agents/skills/triage/SKILL.md` を直接読んだ）
