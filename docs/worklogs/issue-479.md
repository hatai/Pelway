# Issue #479 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `docs/dev-environment.md` の devin_review の記録欄が、2026-12-07 の実測後も「未実測」「停止中」のまま残り、実際に使える条件（`approval-required`・モデル固定・専用設定ルート）が分からない
  確かめ方: 実装前に同節と「レビュー担当の秘密ファイルの遮断と鍵の分割」の記録欄を読み、devin_review の行に実測結果と運用条件が無いことを確認した。実装後は PR 本文に該当箇所の引用を載せる
- 失敗の筋: `notebook_edit` は `permissions.deny` のツール名規則で止まらないのに、手順書が deny だけで止まるように読める、または review-pr で使われてレビューが確認待ちで止まる
  確かめ方: 実装前に `.agents/skills/review-pr/SKILL.md` と `docs/dev-environment.md` にこの制約と回避手順が無いことを確認した。実装後は PR 本文に該当箇所の引用を載せる
- 失敗の筋: Devin CLI に `runtimeMode` の指定が無いという古い記述のままレビュースレッドを立て、`full-access` で `notebook_edit` の確認が自動承認される
  確かめ方: 実装前に `docs/agents/grokbot-runbook.md`・`.agents/skills/review-pr/SKILL.md`・`.agents/skills/implement-issue/SKILL.md` の該当文を確認した。実装後は PR 本文に該当箇所の引用を載せる
- 失敗の筋: MCP の取り込みを止める構成（`read_config_from`・専用 `XDG_CONFIG_HOME`・組織必須プラグインの無効化）が文書に無く、外部 MCP へ接続する devin_review が再び使われる
  確かめ方: 実装前に `docs/dev-environment.md` に専用設定ルートと無効化の記述が無いことを確認した。実装後は PR 本文に該当箇所の引用を載せる

## 失敗の筋（最終）

- 残した筋: devin_review の記録欄と運用条件が古いままだと、`approval-required`・モデル固定・専用設定ルートを外したレビューが再び立つ。最終差分では `docs/dev-environment.md` の devin_review 節と秘密ファイルの記録欄に、実測値・運用条件・実測コメントへのリンクを入れた
- 残した筋: `notebook_edit` は deny のツール名規則で止まらないのに、手順書が deny で足りるように読める。最終差分では `docs/dev-environment.md` と skill `review-pr` に、確認待ちで止める runtimeMode と notebook_edit を使わない手順を入れた
- 残した筋: MCP の取り込みを止める構成が文書に無い。最終差分では `read_config_from`・専用 `XDG_CONFIG_HOME`・組織必須プラグインの無効化と、残る `t3-code` の扱いを入れた
- 外した筋: claude_review の未実測行をこの PR で埋める筋。今回の指示は devin_review の実測の記録に限定するため対象外とし、claude_review の行は変更しなかった

## 実装者メモ（round 1）

対象 head: 7417b9d4bc7bff60def620dd937814ab8103af36

1. 詰まった箇所: 手順 6: `mise run verify` は `deny-check` で RUSTSEC-2026-0650（serde_json 1.0.154）に止まった。変更を退避した同じツリーでも `mise run deny-check` が exit 1 で再現したため、この PR の差分に無関係な main 側の依存 advisory と判断した。`verify-run.test.sh` も `/tmp` の所有者が root でないこの環境では変更の無いツリーで同じく失敗した
2. 曖昧だった文: 「Devin CLI には `runtimeMode` の指定が無く、レビュー用インスタンスのモデルオプションは `mode` だけを受け付ける。」（`docs/agents/grokbot-runbook.md`「レビューを始める」）
3. 仮定と解釈: 今回の指示の範囲は devin_review の実測の記録で、claude_review の未実測行は別の作業に残すと解釈した。`implement-issue` の `Closes` の規則どおり PR では #479 を閉じる形にする
4. 仮定と解釈: `runtimeMode` を devin_review にだけ `approval-required` にするなら、実装担当の委託手順と指揮役の手順も同じ値にしないと運用が戻ると判断し、`implement-issue`・`command-team`・`agent-team.md` も一緒に直した。wording pin は意味の判定ではなく存在の確認なので、対応する既存 pin だけを新しい文言に追従させた
5. 足りなかった情報・検証手段: `/home/hatai/.local/bin/devin` は現在リンク切れで、devin_review の起動ラッパーはこのままでは Devin CLI を実行できない。実測時には動いていたため設定の記録は残るが、運用条件に「実行可能な Devin CLI に解決する」ことを足した。修復はリポジトリ外の環境作業なのでこの PR では行わない
6. 改善案: `.agents/skills/review-pr/SKILL.md` のツール一覧チェックは、Devin の `mcp_call_tool` が見えても拒否される点と exec 経由の確認方法をもっと早く区別して書ける。今回は `t3-code` の一覧と実行可否を分ける文と、`T3_ACP_MCP*` の名前だけを見る確認を足した

使ったスキル: implement-issue、ja-text-communication、writing-for-agents

## 失敗の筋（round 2 の最終）

- 残した筋: PR が `Closes #479` のままだと、claude_review の実測が残る Issue 全体をこの PR が閉じた形になる。最終差分では PR 本文を `Refs #479` にし、本 PR が devin_review 分であることと claude_review の実測が Issue に残ることを明記する（開発リードの直接指示による）
- 残した筋: Devin CLI のレビュー担当が runtimeMode を確認する術がなく、full-access と approval-required を区別できない。最終差分では委託・起動の `Assigned:` 行に runtimeMode を載せ、skill `review-pr` がその値を照合する
- 外した筋: claude_review をこの round で実測して記録する筋。開発リードの指示が「実測するのではなく Issue に残す」なので対象外とした

## 実装者メモ（round 2）

対象 head: 032c44dd7858d8a02a3ba4a8501ef4cbeb5981ec

レビュー（devin/swe-2-1-high/default、run 7484304010、verdict=request-changes、must-fix 2、文書のずれ nit 2）への対応:

1. must-fix 1（`Closes #479` と claude_review の未実測）: 指摘どおり。開発リードの直接指示は claude_review を実測するのではなく `Refs #479` に変えて Issue を閉じない形なので、PR 本文の参照を `Refs #479` にし、devin_review 分であることと claude_review の実測が Issue に残ることを明記する。implement-issue の「`Closes #<N>` を入れる」既定から外れる根拠はこの直接指示で、範囲は PR #1052 の参照形式だけ
2. must-fix 2（runtimeMode の確かめ方が無い）: 委託・起動の `Assigned:` 行に `runtimeMode=` を載せ、skill `review-pr` が 2 行目の値を期待値と照合する形にした。`Reviewer:` 行は従来どおり Assigned の残りをそのまま写すため runtimeMode も残る
3. nit（「次の 3 つ」）: 実際の列挙は 4 項目なので「次の 4 つ」に直した
4. nit（`T3_ACP_MCP_*` の扱い）: exec 経由の MCP 呼び出しは sandbox を迂回しうるため、緩い dev-environment の記述ではなく review-pr の fail-closed を正本にそろえた。1 つでも返れば設定の不備とし、運用条件にも「返さない」を足した
5. 曖昧だった文: 「値は、指揮役の指示の 2 行目 `Assigned: role=implement agent=... model=... effort=...` から写す」（`.agents/skills/implement-issue/SKILL.md`「手順 7」）。Implementer 側には runtimeMode を足さず、reviewer の Assigned だけに足す範囲と解釈した
6. 詰まった箇所: `error: wrong runtime` の立て直しが runbook では担当に関係なく `auto-accept-edits` になっていた。レビュー指摘の範囲を確かめる中で見つけた整合不足なので、Codex・Claude は `auto-accept-edits`、Devin CLI は `approval-required` に分けた
7. 足りなかった情報・検証手段: runtimeMode そのものを T3 の側から独立に読む方法はこの PR では確かめていない。レビューで示された方針どおり、委託・起動の Assigned 行に書いた値との照合に留める

使ったスキル: implement-issue、receiving-code-review

## 実装者メモ（round 3）

対象 head: 15bd28b9d7b004b5a3414c9d7044d317af17356e

Approve（devin/swe-2-1-high/default、run 7485706733）に残った `[文書のずれ]` nit 1 件への対応:

1. nit（`Reviewer:` 行の型に runtimeMode が無い）: 指摘どおり。テンプレートだけを見ると runtimeMode・security・run を写し漏らすため、型の行を Assigned から写す完全な形（`runtimeMode=<auto-accept-edits|approval-required> security=yes run=<委託記録のコメント ID>`）にそろえた
2. 曖昧だった文: 「値は、指示の 2 行目 `Assigned: role=review agent=... model=... effort=... runtimeMode=...` から写す」（`.agents/skills/review-pr/SKILL.md`「手順 4」）
3. 仮定と解釈: `security=yes` は不要な委託では Assigned に無く、その場合は写さない。テンプレートは項目の並びの完全形を示すもので、常に security-review を要求する意味には読まない
4. 詰まった箇所: この round は `[文書のずれ]` の nit だけを直す再対応なので、レビューのラウンド数には数えない。実装者メモの round は作業の記録として 3 に進めた
5. 足りなかった情報・検証手段: テンプレートのずれを検出する既存 pin が無かったため、`scripts/tests/review-delegation-docs.test.sh` に完全形の存在確認を足した。意味の判定はレビューに委ねる

使ったスキル: implement-issue、receiving-code-review
