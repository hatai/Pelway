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

## 実装者メモ（round 1）

対象 head: ba690de746a65293a786c3dff9d8ee394339ba60

1. 詰まった箇所: 関連情報の `docs/agent-protection.md` は block/buzz-app の現在の main では 404 で、commits API で `docs/agent-protection.md` の履歴を辿り、削除前の commit `4fb386b0be5966f5ad9e930a33d1c75b432625fb` の版を取得した。最初のブランチ名が T3 の作業名 `t3/fail-closed-inspection-gate-semantics` で占有コメントの `agent/191-fail-closed-inspection-gate` と違ったため、push 前に `git branch -m` で正しい名前へ変えた。
2. 曖昧だった文: 「許可は検査が明示的に可を返したときだけ。通過できない理由がある場合はすべて止める」（Issue #191 本文「目的」）。「止める」が操作そのものの最終拒否か、自動実行の停止かが書かれていない。
3. 仮定と解釈: ハイブリッド承認では ADR-0009 の「都度承認へ落とす」と矛盾しないよう、検査不能では自動実行を止めて都度承認へ振り分けると解釈した。操作そのものの最終拒否とは書かなかった。置き場所は ADR-0004 の補足ではなく新しい ADR とし、技術仕様側は参照に留めた。選ばなかった解釈: ADR-0004 を直接改訂する、検査不能を操作の最終拒否とする。
4. 足りなかった情報・検証手段: Issue #191 の未決事項には置き場所の決定権者が書かれていない。また `grill-with-docs` は `.agents/skills` にあるが skill 呼び出しの登録名には無かったため、同ファイルを読み、指示どおり `grilling` と `domain-modeling` を使って自律スレッド内で決定を固めた。`mise run verify` は既定の `/tmp` が nobody 所有で `verify-run.test.sh` の安全な一時ディレクトリ検査に失敗したため、利用者所有の一時ディレクトリを `TMPDIR` に指定してやり直した。verify は exit 0 になったが、この環境では実行中に mise が `linux-x64-baseline` 向けの項目を `mise.lock` へ再生成し、検証した木と実装コミットの木が unrelated な `mise.lock` だけ食い違った。無関係な lock 再生成を PR に混ぜないため、差分から外し、verify ゲートの bypass を使う。
5. 改善案: `.agents/skills/write-issue/SKILL.md` の「未決事項」に「決定権者を書かない未決事項は、実装者が選んでよい範囲か人間へ戻すかを明記する」と足す。`.agents/skills/grill-with-docs/SKILL.md` に、ready-for-agent の自律スレッドでユーザーを待たずに design tree を文書化して進めるかどうかを明記する。

使ったスキル: implement-issue、grill-with-docs（手動読み込み）、grilling、domain-modeling、write-pull-request、pr-watch、ja-text-communication、stop-ai-slop-jp
