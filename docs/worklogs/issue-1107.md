# Issue #1107 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: Cargo.lock に ecdsa v0.17.0（yank 済み）が残ったままになっている。
  確かめ方: `grep -n -A1 '^name = "ecdsa"$' Cargo.lock` の `version` が `0.17.0` であること、`mise run deny-check` が `error[yanked]: detected yanked crate` で非 0 で終わること。
- 失敗の筋: ecdsa の更新で署名まわりのワイヤ形式・契約が変わる。
  確かめ方: 新しいテストは書かない（理由: 受け入れ条件は「既存のテストが無変更で pass する」であり、確かめ方は `mise run verify` の既存の test・contract:typegen-check）。`mise run verify` の終了コードで確かめる。

## 実装者メモ（round 1）

対象 head: 2dd55977ab050b3957d14d11a7815e139eee6e5b

1. 詰まった箇所: 手順 6: `mise run verify` が `script-test` の `.agents/skills/verify-pelway/verify-run.test.sh`（`make_run_dir`・`locks_dir_ready` の 6 件）で失敗した。この環境の `/tmp` の所有者が `nobody` (65534) のため `dir_chain_safe` が /tmp 以下を拒む。変更を退避した base (760b1704f) で同じ 6 件が再現し、環境起因として扱い、`PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push した。deny-check を含むほかのタスクは通った。
2. 曖昧だった文: 「ecdsa だけを 0.17.1 に、Cargo.lock 以外は触らない」（Issue #1107 の hatai のコメント）
3. 仮定と解釈: p521 0.14.0 も yank 済みで RUSTSEC-2026-0662 の対象のため、p521 も 0.14.1 に上げた（deny-check は ecdsa のみでは通らない）。範囲に入れることと鍵のローテーションが不要なことは hatai が判断した（Issue のコメント）。選ばなかった解釈: p521 は対象外なので止まる。
4. 足りなかった情報・検証手段: `cargo update` が毎回 tempfile 3.27.0 の依存辺を getrandom 0.4.3 → 0.3.4 に書き換える（要件 `>=0.3.0, <0.5` の両方可）。手で 0.4.3 に戻した（`cargo metadata --locked` は通る）。初回の verify 中断で `client/.contract-typegen-check.pciqf2/` が残り、2 回目の hk-check が落ちた（削除して解消）。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「手順 6」に「verify が中断されたあとに `mise run verify` をやり直すときは、`client/.contract-typegen-check.*` が残っていれば削除してから行う」を足す。

使ったスキル: implement-issue
