# Issue #191 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 検査ゲートの意味論を ADR だけに書き、ツール中継・gateway を読む人が技術仕様側で見落とす
  確かめ方: `docs/technical.md` と `docs/technical/v0.7/body/11-integrations.md` に ADR への参照と適用範囲があることを目視で確認する
- 失敗の筋: ハイブリッド承認の番人だけを厳しく書き、機械的検査や gateway 側の検査不能が例外的に通る読み方を残す
  確かめ方: ADR 本文で機械的検査・モデル審査・gateway の検査ゲートを同じ意味論に含めることを目視で確認する
- 失敗の筋: 「拒否」を操作の最終拒否と書きすぎて、ADR-0009 の「都度承認へ落とす」と矛盾する
  確かめ方: ADR と `docs/technical/v0.7/body/03-ai-bot-runtime.md` で、自動実行を止めることと都度承認へ落とすことを分けた文を目視で確認する
- 失敗の筋: タイムアウトや形式不正を列挙するだけで、何をもって「可」とするかが分からない
  確かめ方: 可の条件（完全な証拠、応答契約、期限内、対象 snapshot との一致、明示的な可）が ADR に書かれていることを目視で確認する

## grill-with-docs で固めた決定

1. 置き場所は新しい ADR とする。ADR-0004 は操作の段階の決め方、ADR-0009 は型による承認の決定で、検査ゲートの失敗時意味論は別の横断ルールと解釈した。
2. 許可は厳密な肯定結果だけとする。Buzz の exact boolean true の発想を採り、Kubernetes admission の failurePolicy のような fail-open 選択肢は Pelway の検査ゲートには置かない。
3. 拒否側に落ちる理由は、例外、キャンセル、タイムアウト、検査者不在、応答の形式不正、証拠または metadata の欠落・不一致、証拠の期限切れ、判定不能とする。検査をもう一度行うことは妨げないが、前の不確かな検査を許可の根拠にしない。
4. ハイブリッド承認では、検査ゲートが通らないとき自動実行だけを止め、ADR-0009 のとおり都度承認へ落とす。操作そのものの最終拒否とは書かない。
5. 対象はツール中継・gateway の検査ゲートと ADR-0009 の番人に限定する。外部サービスへ送出した後の結果不明は、既存の outcome_unknown の規則に残す。

## 失敗の筋（最終）

- 失敗の筋: 検査ゲートの意味論を ADR だけに書き、ツール中継・gateway を読む人が技術仕様側で見落とす
  確かめ方: `docs/technical.md` と `docs/technical/v0.7/body/11-integrations.md` に ADR 0015 への参照と適用範囲があることを目視で確認する
- 失敗の筋: ハイブリッド承認の番人だけを厳しく書き、機械的検査や gateway 側の検査不能が例外的に通る読み方を残す
  確かめ方: ADR 0015 本文で機械的検査・モデル審査・gateway の検査ゲートを同じ意味論に含めることを目視で確認する
- 失敗の筋: 「拒否」を操作の最終拒否と書きすぎて、ADR-0009 の「都度承認へ落とす」と矛盾する
  確かめ方: ADR 0015 と `docs/technical/v0.7/body/03-ai-bot-runtime.md` で、自動実行を止めることと都度承認へ落とすことを分けた文を目視で確認する
- 失敗の筋: タイムアウトや形式不正を列挙するだけで、何をもって「可」とするかが分からない
  確かめ方: 可の条件（固定された snapshot、完全な証拠、応答契約、期限内、明示的な可）が ADR 0015 に書かれていることを目視で確認する
- 失敗の筋: 参照した Buzz の文書が upstream の現在の main に無く、読者が一次情報へたどり着けない
  確かめ方: ADR 0015 の Buzz 参照が commit 固定の permalink であることを目視で確認する
- 失敗の筋: 検査ゲートの適用範囲を `submit`・`execute_tool` にだけ書き、`resume`・`write`・`cancel` など外部へ dispatch するほかの操作が対象外と読まれる
  確かめ方: `docs/technical/v0.7/body/11-integrations.md` で外部へ dispatch するすべての操作を対象にすると読めることを目視で確認する
- 失敗の筋: 既存の ACP 許可要求の関門が ADR 0015 の対象か不明で、snapshot 一致を検査しない関門が例外として残る
  確かめ方: ADR 0015 の「適用範囲」で ACP の許可要求の関門を含む既存の dispatch 前の関門を対象にすると読めることを目視で確認する
- 失敗の筋: 既存の ACP 許可要求の関門がすでに snapshot 一致を検査していると誤読し、承認後に変わった tool call が古い証跡で許可される経路を見落とす
  確かめ方: ADR 0015 の「適用範囲」では snapshot 一致を規範として課し、Consequences で `answer_permission` がまだ照合していない現状の非適合を読む

## 実装者メモ（round 1）

対象 head: ba690de746a65293a786c3dff9d8ee394339ba60

1. 詰まった箇所: 関連情報の `docs/agent-protection.md` は block/buzz-app の現在の main では 404 で、commits API で `docs/agent-protection.md` の履歴を辿り、削除前の commit `4fb386b0be5966f5ad9e930a33d1c75b432625fb` の版を取得した。最初のブランチ名が T3 の作業名 `t3/fail-closed-inspection-gate-semantics` で占有コメントの `agent/191-fail-closed-inspection-gate` と違ったため、push 前に `git branch -m` で正しい名前へ変えた。
2. 曖昧だった文: 「許可は検査が明示的に可を返したときだけ。通過できない理由がある場合はすべて止める」（Issue #191 本文「目的」）。「止める」が操作そのものの最終拒否か、自動実行の停止かが書かれていない。
3. 仮定と解釈: ハイブリッド承認では ADR-0009 の「都度承認へ落とす」と矛盾しないよう、検査不能では自動実行を止めて都度承認へ振り分けると解釈した。操作そのものの最終拒否とは書かなかった。置き場所は ADR-0004 の補足ではなく新しい ADR とし、技術仕様側は参照に留めた。選ばなかった解釈: ADR-0004 を直接改訂する、検査不能を操作の最終拒否とする。
4. 足りなかった情報・検証手段: Issue #191 の未決事項には置き場所の決定権者が書かれていない。また `grill-with-docs` は `.agents/skills` にあるが skill 呼び出しの登録名には無かったため、同ファイルを読み、指示どおり `grilling` と `domain-modeling` を使って自律スレッド内で決定を固めた。`mise run verify` は既定の `/tmp` が nobody 所有で `verify-run.test.sh` の安全な一時ディレクトリ検査に失敗したため、利用者所有の一時ディレクトリを `TMPDIR` に指定してやり直した。verify は exit 0 になったが、この環境では実行中に mise が `linux-x64-baseline` 向けの項目を `mise.lock` へ再生成し、検証した木と実装コミットの木が unrelated な `mise.lock` だけ食い違った。無関係な lock 再生成を PR に混ぜないため、差分から外し、verify ゲートの bypass を使う。
5. 改善案: `.agents/skills/write-issue/SKILL.md` の「未決事項」に「決定権者を書かない未決事項は、実装者が選んでよい範囲か人間へ戻すかを明記する」と足す。`.agents/skills/grill-with-docs/SKILL.md` に、ready-for-agent の自律スレッドでユーザーを待たずに design tree を文書化して進めるかどうかを明記する。

使ったスキル: implement-issue、grill-with-docs（手動読み込み）、grilling、domain-modeling、write-pull-request、pr-watch、ja-text-communication、stop-ai-slop-jp

## 実装者メモ（round 2）

対象 head: 436b31e9324fe6b7181686ba4e7d3c070c955542

1. 詰まった箇所: レビュー対応: Claude の approve に付いた `[文書のずれ]` nit 2 件だけを直した。ACP の許可要求の関門が ADR 0015 の対象かどうか、および検査ゲートの操作列挙が `submit`・`execute_tool` に狭すぎる点だった。Codex は利用上限でまだ結果が無い。round 2 の verify は新しい RustSec advisory RUSTSEC-2026-0620 で `cargo deny` が失敗したため、修正版がある transitive dependency `curve25519-dalek` を 5.1.0 へ更新した。
2. 曖昧だった文: 「ツール中継・gateway が dispatch 前に行う機械的検査」（docs/adr/0015-inspection-gate-fail-closed.md「決定」）。ACP の許可要求の関門がこの機械的検査に含まれるかが読み取りにくかった。
3. 仮定と解釈: ACP の許可要求の関門は gateway が dispatch 前に操作を止めて検査する関門なので ADR 0015 の対象と解釈し、snapshot 一致を含む可の条件が同じく掛かると書いた。`submit`・`execute_tool` の列挙は例示であって限定ではないと解釈し、外部へ dispatch するすべての操作を対象にそろえた。選ばなかった解釈: ACP の許可要求の関門を適用外とする、操作列挙を `submit`・`execute_tool` に限定する。
4. 足りなかった情報・検証手段: `docs/technical/v0.7/body/11-integrations.md` の IntegrationPort 表の各操作と、既存 `answer_permission` の証跡照合の範囲はレビュー指摘で初めて突き合わせた。実装を変えない範囲で既存実装と ADR の適合をどこへ記録するかは別途必要になる。`cargo deny` の失敗は docs とは無関係だが、CI を通すには依存更新が必要で、`cargo update -p curve25519-dalek --precise 5.1.0` の後に `cargo deny check` が exit 0 になった。
5. 改善案: `.agents/skills/review-pr/SKILL.md` の `[文書のずれ]` の例に「仕様の適用範囲が既存コードの関門を含むか不明なもの」を足す。`docs/technical/v0.7/body/11-integrations.md` に IntegrationPort 表の操作を変更したとき検査ゲートの例示も見直す注記を足す。

使ったスキル: implement-issue、write-pull-request、receiving-code-review、ja-text-communication、stop-ai-slop-jp

## 実装者メモ（round 3）

対象 head: 93e84976dde0e9f40bb18141b2cfbed3fcca26f5

1. 詰まった箇所: レビュー対応: Claude の approve に付いた新しい `[文書のずれ]` nit を直した。round 2 で「既存の関門も snapshot 一致を含む可の条件を同じく満たす」と書いた文が、既存実装がすでに満たしている事実の説明に読める点だった。実際の `answer_permission` は証跡の有無・`outcome_unknown` でないこと・期限切れでないことは検査するが、snapshot hash を dispatch 対象と照合していない。Codex は利用上限のまま結果が無い。
2. 曖昧だった文: 「既存の関門も対象であり、snapshot 一致を含む可の条件を同じく満たす」（round 2 の ADR 0015「適用範囲」）。規範として課す文なのか、現状の実装が満たしている事実なのかが分かれていた。
3. 仮定と解釈: ADR は未来の実装へ課す規範として書き、現状の非適合は Consequences に記録すると解釈した。既存実装の改修は Issue #191 の対象外なので、この PR では実装を変えず、「実装での適合は別 Issue で扱う」と記録した。選ばなかった解釈: ACP の関門を対象外に戻す、この PR で gateway 実装を変える。
4. 足りなかった情報・検証手段: round 2 の時点では `answer_permission` が snapshot hash を dispatch 対象と照合しないことを実コードまで確認していなかった。非適合を追跡する個別 Issue はまだ無く、この PR で起票するかどうかはレビュー指摘だけでは決められないため、ADR への記録に留めた。
5. 改善案: ADR の適用範囲を書くときは「現状そうなっている」と「そうあるべき」を分ける。`.agents/skills/write-pull-request/SKILL.md` か ADR の書き方の参照に、既存実装と食い違う規範を導入するときは Consequences に非適合の現状を書く例を足す。

使ったスキル: implement-issue、write-pull-request、receiving-code-review、ja-text-communication、stop-ai-slop-jp
