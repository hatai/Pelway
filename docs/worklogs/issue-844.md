# Issue #844 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 委託の雛形が `instance.review` の間接表現だけに留まり、実装担当が担当名の `codex`・`claude` を provider インスタンス名に写す経路が残る
  確かめ方: `bash scripts/tests/review-delegation-docs.test.sh` で、3 文書に実値・汎用インスタンスを使わない規則・誤起動時の停止手順があることを確かめる
- 失敗の筋: runbook に実装スレッド用の JSON 例だけがあり、レビュー用 `t3_thread_launch` で `modelSelection.instanceId` と `model` の両方をどう入れるかが分からない
  確かめ方: `bash scripts/tests/t3-tool-args-docs.test.sh` で、レビュー用 JSON 例の形と `instanceId` の値を確かめる
- 失敗の筋: implement-issue・command-team・runbook のどれかだけが更新され、委託経路ごとに違う手順を読む
  確かめ方: `bash scripts/tests/review-delegation-docs.test.sh` で 3 文書の同じ規則を確かめ、PR 本文に該当文を引用する
- 失敗の筋: 具体名を書くことで `agent-team.toml` や `docs/dev-environment.md` との将来のずれが黙って残る
  確かめ方: 文書に main の toml と dev-environment との照合、改名時に同じ PR でそろえる規則があることを引用で確認する

## 失敗の筋（最終）

- 失敗の筋: 委託の雛形が `instance.review` の間接表現だけに留まり、実装担当が担当名の `codex`・`claude` を provider インスタンス名に写す経路が残る
  確かめ方: `.agents/skills/implement-issue/SKILL.md` と `.agents/skills/command-team/SKILL.md` の委託表・JSON 例に実値 `codex_review`・`claude_review`・`devin_review` があることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる
- 失敗の筋: runbook に実装スレッド用の JSON 例だけがあり、レビュー用 `t3_thread_launch` で `modelSelection.instanceId` と `model` の両方をどう入れるかが分からない
  確かめ方: `docs/agents/grokbot-runbook.md` のレビュー用 JSON 例を読み、`bash scripts/tests/t3-tool-args-docs.test.sh` で最上位キー、`instanceId`、空でない `model`、`runtimeMode`、レビュー用ブランチ、Assigned 行を確かめる
- 失敗の筋: implement-issue・command-team・runbook のどれかだけが更新され、委託経路ごとに違う手順を読む
  確かめ方: `bash scripts/tests/review-delegation-docs.test.sh` で 3 文書の同じ規則を確かめ、PR 本文の引用で文面どおり意味を読む
- 失敗の筋: 具体名を書くことで `agent-team.toml` や `docs/dev-environment.md` との将来のずれが黙って残る
  確かめ方: 3 文書に main の toml との照合、dev-environment との照合、改名時に同じ PR でそろえる規則があることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる
- 失敗の筋: レビュー用 JSON 例が Codex の形だけを示し、Claude・Devin CLI で必要なブランチ名や Assigned 行の `agent=`、Devin CLI の `runtimeMode` 扱いまで同じに写す
  確かめ方: `docs/agents/grokbot-runbook.md` の例の直前の説明に、Claude・Devin CLI で換える項目が列挙されていることを読み、`bash scripts/tests/review-delegation-docs.test.sh` で必須文言の存在を確かめる

実装前の筋のうち外したものはない。実装中に「Claude・Devin CLI への写し方」の筋を足した。
## 実装者メモ（round 1）

対象 head: 758ec7a63ccf2fa58a91a7dfcd496d1aa4d418e6

1. 詰まった箇所: レビュー用の `t3_thread_launch` 例を Codex で示すだけでは、Claude・Devin CLI でブランチ名、Assigned 行、Devin CLI の `runtimeMode` の扱いまで同じに写す恐れがあったため、例の直前に担当ごとの置き換えを列挙した。`implement-issue` と `command-team` に同じ委託雛形があるため、片方だけ直すと経路ごとに文面がずれる点にも注意が要った。
2. 曖昧だった文: 「modelSelection には instanceId と model の両方を渡す。」（Issue #844 の決定コメント）
3. 仮定と解釈: 決定コメントの作成者は `pelway-dev[bot]` だが、本文に「hatai 2026-11-27 20:08 JST・開発リード経由」とあり、このスレッド自体が hatai の指示で直接立てられたという依頼文と一致するため、(b) を有効な決定として扱った。選ばなかった解釈: hatai 本人名義のコメントが確認できるまで着手しない。Issue の表題と本文は Codex・Claude が中心だが、同じ委託表にある Devin CLI だけ間接表現のまま残すと 3 担当で規則がずれるため、実値の列挙には `devin_review` も含めた。`command-team` は決定コメントに名前がないが、`implement-issue` と同じ雛形を複写しており、指揮役が実装担当の代わりに委託する経路でも読むため同じ PR で更新した。
4. 足りなかった情報・検証手段: 依頼では最初に `grilling` スキルを使うこととあったが、(b) の方式は Issue の訂正コメントで既に決まっており、実装スレッドから hatai に追加の選択を問う対話形の詰問は行わなかった。代わりに作業ログの失敗の筋とテスト先行で計画を固めた。この進め方は依頼文の厳密な手順から外れるため、人間の判断が要るなら修正 round で扱う。`codex_review`・`claude_review`・`devin_review` の実環境をこの実装スレッドから起動して T3 ツール公開を確かめる検証手段はなく、確認は文書と wording pin・JSON 形のテストまで。初回の `mise run verify` は `/tmp` の権限に依存する `verify-run.test.sh` で落ちたため、`TMPDIR=/verify-tmp` でやり直して通した。
5. 改善案: `implement-issue` と `command-team` に同じ委託 JSON を複写しない形（片方を参照だけにするか、共通の生成雛形にする）を別 Issue で検討すると、今回のような 3 文書同期の失敗の筋を減らせる。

使ったスキル: implement-issue, ja-text-communication, writing-for-agents, writing-skills, test-driven-development, write-pull-request, pr-watch

## 失敗の筋の見直し（round 2）

変化なし（理由: round 2 の修正は実装者メモの記録の食い違いを直すだけで、手順や文書の挙動を変えないため）
