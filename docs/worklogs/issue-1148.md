# Issue #1148 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: Cargo.lock が yank された owned_ttf_parser 0.25.1 を指したまま残り、deny-check が repo 全体を止める。
  確かめ方: `bash scripts/tests/owned-ttf-parser-lock.test.sh` で lock 内の owned_ttf_parser の版を確かめる。
- 失敗の筋: 依存解決で owned_ttf_parser 以外の無関係な crate までついでに更新され、Issue の「他依存のついで更新をしない」に反する。
  確かめ方: `git diff -- Cargo.lock` で変更される package エントリが owned_ttf_parser と、その解消に必要な範囲だけかを確かめる。
- 失敗の筋: 版番号の文字列をgrepするだけの確認になり、Cargo.lock の package エントリ構造を外れた記述を誤って数える。
  確かめ方: `scripts/tests/owned-ttf-parser-lock.test.sh` で `[[package]]` 単位に name と version を対応付けて確かめる。

## 実装者メモ（round 1）

対象 head: fa76bea18bab066e3c22ba4e8507f050e2acdad5

1. 詰まった箇所: 手順 6: `mise run verify` は deny-check・compile・test を通ったが、`.agents/skills/verify-pelway/verify-run.test.sh` だけが `/tmp` の owner が root でも自分でもない環境で失敗した。変更を退避した同じツリーでも同じ 6 件が再現した。
2. 曖昧だった文: 「`mise run verify`（deny-check 含む）が green になる」（Issue #1148 の「受け入れ条件」）
3. 仮定と解釈: owned_ttf_parser 0.25.1 を厳密に要求する上位 crate は無く、ab_glyph の `^0.25` が lock で 0.25.1 を選んでいたと解釈した。owned_ttf_parser 0.25.3 は ab_glyph 0.2.32 と ABI ではなく API 面で非互換なので、ab_glyph 0.2.33 への更新は解消に必要な範囲と判断した。verify-run.test.sh の失敗は環境起因と解釈し、`PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push する。
4. 足りなかった情報・検証手段: crates.io の yank 状態と ab_glyph / owned_ttf_parser の対応関係の一次情報が、手元の crates.io index と compile 出力だけだった。
5. 改善案: `docs/agents/implement-issue-details.md`の「verify の失敗が自分の変更と無関係に見えるとき」に「依存更新で verify が複数の原因で失敗するときは、依存起因を直した後の再実行で残る失敗だけを環境起因と判定する」と足す。

使ったスキル: implement-issue、write-pull-request、`.agents/skills/diagnosing-bugs`
