# Issue #1821 の作業ログ

## 原因

失敗していた SQL（base `1171b04018784681700171225dc20211cd5aadc2` の `crates/pelway-http/tests/demo_server.rs` 908〜918 行）は、`pg_locks` を 2 回読む 1 本のクエリで、1 回目に migration lock を待つ接続があることを確かめ、2 回目で見えた advisory lock の backend を切り、返り値がちょうど 2 になることを期待していた。しかし `pg_locks` はトランザクションの snapshot ではなく、読み出しのたびに lock manager の状態を集めるビューなので、同じ SQL の中の 2 回の読み出しも同じ時点の状態を返さない。

実際の `EXPLAIN` では、外側の `Function Scan on pg_catalog.pg_lock_status` が nested loop の外側に置かれ、`CTE Scan on waiting` はその内側だった。

```text
Nested Loop
  ->  Nested Loop
        ->  Function Scan on pg_catalog.pg_lock_status l
  ->  CTE Scan on waiting
```

`pg_lock_status` は最初に呼ばれた時点で lock 情報を集める。nested loop は外側の行を取ってから内側を読むため、外側スキャンがサーバー固有 lock だけを集めた後に子プロセスが migration lock 待ちへ入り、waiting 側の集計だけがその待ちを見る順序があり得る。このときクエリはサーバー固有 lock の backend だけを切り、返り値は 1 になる。次のポーリングでは migration lock 待ちの backend だけが残り、やはり 1 になる。どちらの回も 2 にならないので、切断自体は行われたのに `was_cut` は true にならず、5 秒後に `lock を待つ接続と、使っている印の接続を切ること` で失敗する。

CI の 2 件でも、失敗は coverage 実行だけで、同じ断言のまま 5 秒のポーリングを使い切っていた（run `52545510935` は `FAIL [5.402s]`、run `52445547738` は `FAIL [7.304s]`。後者は scratch DB 作成を含む全体時間）。PostgreSQL コンテナのログにはポーリング間隔に近い間隔の administrator terminate も見えるが、`DROP DATABASE ... WITH (FORCE)` も同じメッセージを出すため、これは補助的な符合とだけ扱った。主な根拠はクエリ計画と `pg_locks` の読み取り単位である。

## 補助の切り分け

調査中に TCP プロキシで PostgreSQL の新規接続を 6 秒遅らせると、子プロセスが migration lock 待ちへ入る前に `persistence failed: timed out` で終了し、同じ断言が同じ形で失敗することも確かめた。CI の直接の原因と断定はできないが、起動時の失敗があっても stderr が捨てられて判別できないことは分かった。このため、修正では切断の同期を直すだけでなく、失敗時の診断も残す。

## 修正

- テスト側で `pg_locks` を 1 回だけ読み、サーバー固有 lock と migration lock 待ちの 2 行がそろうまで待つ。そろったときに観察した pid を明示して `pg_terminate_backend` し、2 件とも通知できたことを確かめる。観察と切断を 1 本の SQL に混ぜない。
- 子プロセスの stderr を pipe に変え、前提状態へ入れなかったときの断言に exit status・観察した lock 行・切断結果・stderr を出す。
- 同期に失敗したときは子プロセスを止めてから失敗する。成功経路の振る舞い（stdout が空、起動待ちを始めず、非 zero で終了する）は変えていない。

## 確認

- `scripts/test-db -p pelway-http --test demo_server connection_lost_during_startup_exits_instead_of_safe_mode`: pass（1.240s）。
- 使い捨て PostgreSQL の下で `cargo llvm-cov nextest -p pelway-http --locked --no-cfg-coverage --test demo_server -E 'test(connection_lost_during_startup_exits_instead_of_safe_mode)' --lcov --output-path <run ごとのファイル>` を 20 回実行: 20 pass / 0 fail。各回 1 件 pass、13 件 skip。
- 同じ差分で全体の `mise run coverage` を 1 回試したところ、対象テストは pass したが、既知の対象外 Issue #1606 に当たる `pelway-llm::gateway` の 2 件が失敗した。対象テストの繰り返し結果は、この失敗とは別に上記のとおり記録した。
- `mise run verify` の結果は PR 本文に記載する。
