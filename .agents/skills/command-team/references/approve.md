# 有効な Approve と QA の合格

skill `command-team` の「hatai のレビューの扱い」「マージ」で、Approve か QA の合格を数えるときに読む。節の名前だけで指すものは `SKILL.md` の節で、そこから `references/` の詳細へ進む。「詳細文書」は `docs/agents/command-team-details.md` を指す。止まる条件の正本は `SKILL.md` の「止まる条件」である。

## 有効な Approve

有効な Approve: `pelway-review` の最新の有効なレビューが APPROVED で、対象が主 PR の現在の head であるもの（head が変われば失効し、レビューが無いものとして扱う。dismiss されたレビューは数えない）。投稿したレビュー担当が後から `error:` が `設定の不備:` で始まる `verdict: failed` を報告したレビューは、Approve・Request changes のどちらも数えない（開始時の設定チェックに失敗したレビューは結果を採用しない決まりによる。GitHub 上の投稿は残るため、環境の修復と投稿の dismiss は人間が扱う。同じ環境では同じ結果になるため、再委託では置き換えない）。その報告の対象は、対象 PR に残される `[review-invalid]` の記録（対象の PR・SHA・レビューを特定する定型コメント。形・記録として数える作成者（`pelway-dev[bot]` だけ）・解消の照合は `.agents/skills/coordinate-review/references/review-exceptions.md` の「投稿後の `設定の不備:` の記録（無効記録）」が正本）で確かめる。未解消の記録が主 PR に 1 件でもあるあいだは、記録のレビューに限らず、その PR のどの Approve も有効な Approve に数えない（同じ head に別の担当の Approve が先にあっても数えない）。承認の判定はこの定義を通るため、環境の修復とすべての記録の解消までは、その PR の作業の再開も Ready to merge もキュー投入も行わない。記録の解消は、記録のレビューを hatai が手で dismiss したこと（push による自動の取り消しは数えない）か、`review: unknown` の記録と対象を dismiss で確かめられない記録では hatai の解消コメント（`[review-invalid-resolved]`。エージェントは書かない）で確かめる。すべての記録が解消した後も、記録の対象の head（解消コメントで解消した記録では現在の head）が現在の head なら、記録の `to:` の担当の再レビュー（すべての記録の解消の後に残した委託記録の実行の投稿で、同じ head を向いた、dismiss されていないもの。条件と始め方は `.agents/skills/coordinate-review/references/review-exceptions.md` の同じ節）がそろうまで、その head の Approve を数えない。

fleet 外の作成者の PR では、有効な Approve にさらに次を要する。レビュー本文に `Scope: external-pr issue=<N> record=<コメント ID>` の行があり、`issue` が対象 Issue、`record` が external-pr-scope の現行記録のコメント ID と一致し、その現行記録が有効であること。形と現行記録・有効の定義は `docs/agents/command-team-details.md` の「fleet 外の作成者の PR」が正本。行が無い、記録と合わない、または現行記録が無効になった Approve は有効な Approve に数えず、新しい現行記録を残してレビューを取り直す。

hatai へのレビュー依頼（「hatai 待ち」の定型コメント・終了条件・Status の扱い）と、hatai が紐づく PR にレビュー・コメントを投稿したときの伝達の手順は、`docs/agents/command-team-details.md` の「hatai のレビューの扱い」に従う。巡回での検知と Status の反映は runbook の「ボードと巡回」の「hatai のレビューに関する連動」が正本。

## QA 合格コメント

- QA の合格は PR コメントで残す。PR 本文だけの「合格」は無効。形と、合格として数える条件（`pelway-qa[bot]` の Bot であること・投稿の後に編集されていないこと・1 行目・`sha:`・`run:`）と確かめ方のコマンドは、`docs/agents/qa-checklist.md` の「合格として数えるもの」に従う
- 作成者の login だけでは足りない。実装担当の App（`pelway-dev`）など Issues・PR の書き込み権限を持つ名義は、ほかの名義のコメントを編集できるため、古い合格コメントの `sha:` を新しい head に書き換えると、作成者・1 行目・SHA の一致がすべて通ってしまう。編集されたコメントは、作成者が `pelway-qa[bot]` でも数えない
- ほかの作成者のコメントは、本文の形と SHA が合っていても QA の合格に数えない。hatai の名義のコメントも QA の合格に数えず、`pelway-qa` の名義のコメントは hatai 本人の裏付けに数えない（Issue #480 の決定）
- `pelway-qa` の名義で合格コメントを投稿できないあいだ（App のトークンが使えないなど）は、QA の合格をもとにキューへ投入しない。投入せずに止め、hatai に報告する（admin マージの対象には加えない。対象は `SKILL.md` の「マージ」の 3 つだけ）
- 指揮役は、コメントの `sha:` が PR の現在の head と一致することを確かめてから投入する（head が変わったら QA のやり直しを依頼する）
