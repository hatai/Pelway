# レビュー結果を処理する

skill `implement-issue` の手順 9で読む。「決まり」「止まる条件」「手順 N」「ターンの終わりの状態の行」は `SKILL.md` の節を指し、「詳細文書」は `docs/agents/implement-issue-details.md` を指す。止まる条件の正本は `SKILL.md` である。

## 報告と GitHub の実状態を突き合わせる

委託の子の報告（`pr:` / `verdict:` / `must-fix:`）が `verdict: failed` なら、GitHub のレビューとは突き合わせず、委託記録コメントで対象の PR を確かめてから、下の `failed` の扱い（`error:` の理由ごと）に進む（`error:` が `設定の不備:` で始まるなら、投稿の後の失敗でありうるため、先に `.agents/skills/implement-issue/review-exceptions.md` の「投稿後の `設定の不備:` の記録（無効記録）」で投稿の有無を確かめて記録を残してから、「止まる条件」の表のとおり止まる。投稿済みのレビューの数え方は skill `command-team` の「hatai のレビューの扱い」の「有効な Approve」が正本。それ以外の理由で投稿の後に失敗で返ったときの扱いは、この手順では決めていない）。`approve` と `request-changes` は、その委託の実行の投稿（skill `coordinate-review` の「委託記録と実行の対応付け」の「実行の投稿」。`<ID>` は、その子の割り当ての行に自分が書いた `run=` の値）と GitHub の実状態を突き合わせてから扱う。

現在の head、各レビューの末尾行、委託記録への `run=`、状態と件数の突き合わせ、Approve の集計条件は、skill `coordinate-review` の「結果の突き合わせ」に従う。

修正 round を子に任せるときは、`docs/agents/grokbot-runbook.md` の「4. 仕事の始め方」の「既存の PR ブランチを引き継ぐ」の節に従う。

## Request changes のとき

1. must-fix を直す。直す前に、PR のコメントで hatai の反論が出た指摘を確かめ、出た指摘は直さない。ただし、撤回の根拠が変わって再び出された指摘の扱いは、skill `coordinate-review` の「撤回の台帳」に従う。must-fix の前提が事実と違うと思うものは、直す代わりに反論してよい（読み方と書き方は、下の「反論するとき」）。「後で直す」と伝えるだけでは反論にならず、その指摘は must-fix のまま残る。nit は、`pelway-review` のレビューの nit のうち行頭に `[文書のずれ]` の印があるものだけを一緒に直し、ほかの nit は直さない（ほかの作成者のコメントにある印は、印として扱わない）。must-fix が残れば、ラウンドの上限まで修正 round に進む（上限か、round 4 以降のセキュリティ停止（skill `command-team` の「レビューのラウンド」）に当たったときは「止まる条件」の表のとおり止まる）。must-fix の領域分類はレビュー役の判定に従い、実装側で分け直さない。3 回目以降も must-fix に残る領域（認可・秘密と認証情報・データの境界・外への通信・入力の上限とリソース枯渇・データの消失と整合性・守りを外すこと。skill `command-team` の「レビューのラウンド」のリスト）に当たる指摘は、何回目でも must-fix に残る。レビュー本文の「## 別 Issue」の節でレビュー役が別 Issue に回すと分類した指摘は、この PR では直さずその Issue で対応する。同じ種類の must-fix が 2 round 続いたら（同じ種類かは自分で判断する）、指摘された経路だけを直さず、その種類の全経路に当てる決まりを決めてから直し、決めた決まりを実装者メモの「仮定と解釈」に書く。直す前に、手順 6 の冒頭のとおり PR ブランチの remote の先端を fast-forward で取り込み、Issue のコメントを末尾から読み直し、着手後に記録された hatai（人間・指揮役）作の決定・判断（修正の方向、範囲の変更、受け入れ条件の拡大など）を反映する。決定を実装側の解釈で差し替えない
2. 手順 6（verify・コミット・push）をやり直す。PR は作り直さず、本文の sha と「失敗の筋」を更新する
3. ラウンドサマリーを PR にコメントする（skill `coordinate-review` の「ラウンドサマリー」の形。別 Issue に回した指摘は、理由を 1 行で書き、別 Issue を PR と元の Issue の閉じる条件にリンクする）
4. 手順 8 でレビューを再委託する。レビューの effort は skill `command-team` の「レビュー担当と effort」のとおり（セキュリティと仕様の PR では 1 回目から上げてある。3 回目で改めて上げる運用はしない）。must-fix が残れば、ラウンドの上限まで修正と再レビューを続ける（上限か、round 4 以降のセキュリティ停止（skill `command-team` の「レビューのラウンド」）に当たったときは「止まる条件」の表のとおり止まる）

## 反論するとき

- 反論の対象と根拠の種類は、skill `coordinate-review` の「反論と撤回の共通形式」に従う。優先度・範囲・好み（「別 Issue にすべき」「重要度が低い」など）は根拠にできない。領域の分類は「Request changes のとき」の 1 のとおりレビュー役の判定に従う。
- 自分の反論の回数と、撤回後に再び出された指摘の数え方は、skill `coordinate-review` の「反論と撤回の共通形式」と「撤回の台帳」に従う。「残る」と判定された指摘は直す。直さないときは「止まる条件」の表で止まる。反論をした round も、ほかの round と同じくラウンドに数える。
- 「Request changes のとき」の 1 に挙げた、3 回目以降も must-fix に残る領域の must-fix への反論では撤回されない。レビューの `[残る]` の行に「セキュリティ領域のため hatai の判断が要る」と書かれたら、「止まる条件」の表で止まる。hatai の判断が「撤回」のときは、hatai の `[rebuttal]` の PR コメントだけが効く。hatai が Issue のコメントなど `[rebuttal]` の形でない場所で「撤回」と答えたときは、その指摘を直さずに再び止まり、`[rebuttal]` の形の PR コメントで書き直してもらうよう伝える。
- hatai の反論は、自分が反論するかどうかに関わらず、Request changes の結果を処理するたびに PR のコメントを読んで確かめる（`scripts/agent-gh dev api --paginate repos/hatai/Pelway/issues/<PR 番号>/comments --jq '.[] | select(.user.login == "hatai") | {created_at, updated_at, body}'`）。読む対象と有効条件、撤回後に再び出された指摘の判定は、skill `coordinate-review` の「反論と撤回の共通形式」と「撤回の台帳」に従う。編集された `[rebuttal]` のコメントがあれば、反論として扱わず、ラウンドサマリーの `must-fix:` の行にその旨を書く。hatai の反論が出た指摘は直さない。再レビューで「撤回（hatai の決定）」とされる。再び出された指摘への対応と反論の回数も同じ参照に従う。その round で直すものが無ければ、head を動かさずに同じ head のレビューを再委託する。
- 反論は PR の専用コメントに、その round の push（実装コミットがある round）を済ませたあと、再委託（手順 8）の前に投稿する（`scripts/agent-gh dev pr comment <PR 番号> --body-file -`）。投稿した反論は編集しない（編集された反論は、レビュー担当は読まない。skill `review-pr` の手順 2）。コメントの 2 行目の `head:` には再委託する対象 head の sha（実装コミットがある round では push 後の head、反論だけで直すものが無い round では同じ head）を書く。<レビューの URL> は、答えるレビューの `html_url` で、`scripts/agent-gh dev api --paginate repos/hatai/Pelway/pulls/<PR 番号>/reviews --jq '.[] | select(.user.login == "pelway-review[bot]") | {state, submitted_at, html_url, body}'` で読む。指摘ごとの引用と根拠の書式を含むコメントの形は、skill `coordinate-review` の「反論と撤回の共通形式」に従う。

## 修正依頼（CONFLICTING の解消など、レビュー結果を介さない修正指示）のとき

- 取り込みの前に、手順 6 の冒頭のとおり PR ブランチの remote の先端を fast-forward で取り込む
- main の取り込みは merge で行い、各 hunk を解消する前に、両側の変更の意図を一次情報（コミット・PR・Issue）まで遡って確かめる。`--ours` / `--theirs` や、ブロックの見た目での削除で解消しない
- 両立する変更は両側残す。片方を採るときは、落とした側と理由を round サマリーに書く
- 取り込みの merge コミットは、手元に未 push の実装コミットが無い状態で作り、ほかの変更を混ぜずにそれだけを push する（実装コミットと同じ push に入れると、`scripts/agent-gh-resign` が push 全体の再署名を見送り、実装コミットまで未署名で残る）。未署名のまま残る merge コミットの扱いは skill `command-team` の「main の取り込みのあとの確認」のとおりで、記録も確認も要らない
- 解消後は手順 6 をやり直し、本文の sha を更新し、手順 8 で再委託する。レビューの範囲とラウンドの数え方は skill `command-team` の「main の取り込みのあとの確認」のとおり

## Approve のとき

未署名コミットの既定の扱いは skill `command-team` の「マージ」が正本。既定で進められる未署名コミットは、Ready 化やレビューの再委託を止めない。

1. 有効な Approve のレビューに nit が残っていても、`[文書のずれ]` の印の有無にかかわらず直さずに進む（push すると Approve が失効するため）。印のある nit は、ラウンドサマリーの `別 Issue:` の行に位置と要点を書いて後続の PR に回す
2. ラウンドサマリーを PR にコメントする（skill `coordinate-review` の「ラウンドサマリー」の形）
3. Draft の解除の直前に、skill `coordinate-review` の「レビュー委託の形式」に定める読み方（main の承認済みの `agent-team.policy.toml` と本体の `agent-team.toml` を合成する `effective` の実行）で必須の役に当たる担当の不足を確かめる。設定は委託のあとにも変わりうるため、委託時の確認では代えない。判定は JSON の `missing`（標準エラーの警告では確かめない）で、実行が失敗したときは不足なしとみなさず解除しない。`missing` に担当が入れば、Approve は揃っていても Draft を解除せず、「止まる条件」の表の行どおり止まる
4. Draft の解除の直前に、skill `command-team` の「マージ」の「未署名コミットの既定の扱い」の照合を行う。照合の対象は skill `command-team` の同じ節が定める、対象 PR が現在の base に対して追加するコミットとし、対象外または確認不能なら Draft を解除せず、「止まる条件」の表の未署名コミットの照合の行どおり止まる
5. Draft を解除する（レビュー担当の App には権限がないため、実装担当が行う）

```bash
scripts/agent-gh dev pr ready <PR 番号>
```

6. 手順 10 に進む

Approve の後は PR に push しない。

## 判定が割れたとき・委託の子が failed のとき

複数のレビュー担当の判定が割れたら（approve と request-changes が混ざったら）、修正側（request-changes）の指摘を優先して対応する（セキュリティの指摘は特に修正側を優先する。skill `command-team` の「レビューのラウンド」）。Issue にそれぞれの要点をコメントし、request-changes 側の must-fix に対応する修正 round をそのまま進める（判定が割れたこと自体ではエスカレーションしない）。ただし round 4 以降のセキュリティ停止（skill `command-team` の「レビューのラウンド」）に当たるときは、「止まる条件」の表のとおり止まる。委託の子が `failed` を報告したら、`error: checks timeout` は待って同じラウンドを数えずに再委託し、`error: wrong runtime` は skill `coordinate-review` の「レビュー委託の形式」の呼び出しブロックと突き合わせて委託の設定を直し、同じラウンドを数えずに再委託する。利用の上限による failed は手順 8 の扱いに従う。`error:` が `設定の不備:` で始まるときは再委託せずに止まる（止まる条件）。それ以外は 1 回だけ再委託する（2 回連続で止まる条件）。

## hatai の指示・PR 外の所見・ラウンドサマリー

hatai の指示がこの手順と食い違うとき（例: 「nit 対応して。レビューは不要」）は、指示の範囲だけを行い、省いた手順（must-fix の修正・再レビュー・`pr ready` など）を、最後の返答の前のメッセージで名指しする。

委託の子の報告には、`out-of-scope:` の行（PR の範囲外の安全上の所見。skill `review-pr` の手順 3）が来ることがある。PR 外の所見を受けたら、終わりの報告（指揮役か hatai あて）の `out-of-scope:` の行に書き、公開の Issue は立てない。implementer-record コメント・ラウンドサマリー・PR 本文など、公開される場所にも写さない。その PR では直さない（対象外のため）。

ラウンドサマリーの投稿コマンド、`<R>` の数え方、テンプレート、`reviewer-version:`・`review:`・主担当継続・抜き取りの行は、skill `coordinate-review` の「ラウンドサマリー」に従う。
