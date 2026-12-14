# Issue #685 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `.github/workflows/` への変更を含む push を createCommitOnBranch で作り直そうとして失敗し、元ブランチが巻き戻ったまま残る。
  確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_workflow_guard` で、workflow 変更を含むコミットを push した後に ref 更新 API が呼ばれないことと、リモート先頭が動かないことを確かめる。
- 失敗の筋: 以前からブランチに残っている署名なしコミットまで対象に拾い、今回 push した範囲外のコミットを不完全に作り直す。
  確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_current_push_only` で、直前の人間コミットを基点に渡したとき mutation が今回の App コミット 1 件だけであることを確かめる。
- 失敗の筋: mutation の失敗後に復元処理へ頼るため、復元できない場合にブランチ内容が部分的に脱落する。
  確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_mutation_failure` で、失敗時に元ブランチへの PATCH が 0 回でリモート先頭が変わらないことを確かめる。
- 失敗の筋: 付け替え後の食い違いが標準エラーだけに残り、巡回側が検知できない。
  確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_postverify_alert` と `bash scripts/tests/conductor-watch-resign-alert.test.sh` で、キューへの通知と conductor-watch の出力・消費を確かめる。
## 失敗の筋（最終）
- 失敗の筋: `.github/workflows/` への変更を含む push を createCommitOnBranch で作り直そうとして失敗し、元ブランチが巻き戻ったまま残る。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_workflow_guard` で、ref 作成・更新 API が呼ばれずリモート先頭が変わらないことを確かめる。
- 失敗の筋: 以前からブランチに残っている署名なしコミットまで対象に拾い、今回 push した範囲外のコミットを不完全に作り直す。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_current_push_only` で、mutation が今回の App コミット 1 件だけであることを確かめる。
- 失敗の筋: author または committer の名前か email が対象 App でないコミットを API 上の App 名義に取り違えて再作成し、監査上の帰属を壊す。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_human_in_push` と `resign_bot_email_mismatch` で、API 呼び出しが 0 回で警告が出ることを確かめる。
- 失敗の筋: refspec を省いた push で base が `agent-gh-resign` に渡らず、base 未指定の fail-closed 動作によって署名なしのコミットが残る。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `push_upstream_fallback` で、refspec を省いた push の最終状態が署名付きになることを確かめる。
- 失敗の筋: 空コミット、mode 変更、symlink、submodule、マージなど API で表現できないコミットを部分的に作り直し、tree が元と食い違う。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `check_unrepresentable` で、各種類について ref 作成・更新 API が呼ばれずリモート先頭が変わらないことを確かめる。
- 失敗の筋: mutation の途中失敗で、作成済みの分だけ元ブランチに反映された部分状態が残る。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_mutation_failure` で、元ブランチへの PATCH が 0 回、一時ブランチの DELETE が 1 回、リモート先頭が元の SHA のままであることを確かめる。
- 失敗の筋: 付け替え後の食い違いが標準エラーだけに残り、巡回側が検知できない。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_postverify_alert` と `bash scripts/tests/conductor-watch-resign-alert.test.sh` で、キュー通知、conductor-watch の出力、不正値の拒否を確かめる。
- 失敗の筋: `resign-alert` の `reason` が文字列でない要求で巡回が TypeError で落ち、後ろに並ぶ正当なキュー要求まで止まる。確かめ方: `bash scripts/tests/conductor-watch-resign-alert.test.sh` の `bad_reason` で、`.error` と `QUEUE ... error` 行が出て、後ろの正当な要求が同じ巡回で処理されることを確かめる。
- 失敗の筋: 作り直した先頭 tree が元と違うのに元ブランチを動かし、再現できない差分を署名付きに見せる。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_tree_mismatch` で、終了コード 4・元ブランチへの PATCH 0 回・DELETE 1 回・リモート先頭不変を確かめる。
- 失敗の筋: 署名済みと署名なしが混ざる範囲を作り直し、既存の署名済みコミットの親関係を壊す。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_mixed_signatures` で、警告が出て gh api 0 回・リモート先頭不変であることを確かめる。
- 失敗の筋: 先頭コミットが push 前のリモート先頭に直結しない範囲を作り直し、amend や rebase で外れた履歴を別の形に付け替える。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_nonff_base` で、警告が出て gh api 0 回・リモート先頭不変であることを確かめる。
- 失敗の筋: refspec らしい位置引数を remote と取り違え、存在しない追跡 ref を引いて今回のコミットを署名しない。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `push_origin_only` で remote だけを指定した push の最終状態が署名付きで mutation が 1 件であることを確かめる。`git push HEAD` と `git push <branch>` は git 2.56.1 が remote 解釈で拒否することを実機で確かめたため、これらの形で push が成功する経路は試験にできない。
- 失敗の筋: refs/replace で内容だけを差し替えたコミットを読み、実際に push したものと違う内容に Verified 署名を付ける。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_replace_fixture` で、replace ref を置いても元の内容が再現されることを確かめる。
- 失敗の筋: fallback の実 push repository を upstream の remote と取り違え、今回 push していない remote の同名ブランチを見て署名しない、または範囲外を付け替える。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `pushreal_branch_pushremote_mismatch`・`pushreal_pushdefault_mismatch`・`pushreal_repo_only_mismatch`・`pushreal_positional_beats_repo`・`pushreal_url_single` で、upstream 側の ref API が 0 回であることを確かめる。
- 失敗の筋: createCommitOnBranch の途中に別の push が入り、元ブランチの force 付け替えがそのコミットを上書きする。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_lease_race` で、並行 push fixture が元ブランチに残り、一時ブランチの DELETE が 1 回、非 0で終わることを確かめる。
- 失敗の筋: 再署名開始前に別の push が追跡 ref を進め、今回送っていないコミットまで再署名の終点に含める。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_track_race` で、追跡 ref が送信 SHA と違うとき API 0 回・リモート先頭不変で中止することを確かめる。
- 失敗の筋: fetch URL と push URL が別リポジトリを指す remote で、API・fetch・付け替えの対象が分かれて誤った側に一時 ref を作る。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `resign_pushurl_mismatch` で、API 0 回・両側の元ブランチ不変・両側に一時 ref を作らないことを確かめる。
- 失敗の筋: 付け替え後検証アラートの予測できる一時パスに symlink や FIFO を置き、キュー外のファイルを JSON で上書きする、または書き込みを止める。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `alert_guard_symlink` と `alert_guard_fifo` で、被害ファイル不変・アラート未作成・ timeout せず拒否されることを確かめる。
- 失敗の筋: `PELWAY_RESIGN_ALERT_TEST_TOKEN` に区切りを越える値を入れ、dir_fd の外へ出てキュー外の `.json` を作成・置き換える。確かめ方: `bash scripts/tests/agent-gh-resign.test.sh` の `alert_token_traversal` で、通知を書かずに拒否されキュー外の被害ファイルが変わらないことを確かめる。

実装前の筋のうち外したものはない。round 2 で upstream fallback の base 欠落と、bot 名に外部の email を組み合わせたコミットの筋を足した。round 3 でキューの型崩れ、tree 照合、署名済み・署名なしの混在、base 非直結の筋を足した。round 4 で位置引数と remote の取り違えの筋を足した。round 5 で refs/replace の筋を足した。round 6 で push repository の取り違えと並行 push の上書きの筋を足した。round 7 で送信 SHA 固定と fetch URL・push URL の相違の筋を足した。round 8 でアラート一時ファイルの symlink/FIFO の筋を足した。round 9 で test token の区切り越えの筋を足した。
## 実装者メモ（round 1）
対象 head: 1ed88f089cec861a336bddb6613c7a49cbf00f30
1. 詰まった箇所: 手順 6 の `mise run verify`: 2 回ともホスト全体のディスク満杯で Rust のリンク段が `No space left on device` / Bus error で潰れ、コードの失敗と環境起因の失敗を分けるために空き容量とログを照合した。テスト番号の直し中にもディスク満杯でテスト末尾が欠け、直前の出力から復元して `bash -n` と対象テストで確かめた。
2. 曖昧だった文: 「re-sign で全コミットを忠実に再現できない場合は ref を動かさない」（Issue #685 の「解決方針」）
3. 仮定と解釈: 「全コミット」はブランチ上の全履歴ではなく、判断コメントで確定した「今回 push した App コミットのみ」と解釈した。author/committer が対象 App でないコミットは再現せず、push 全体を署名なしのまま残す解釈を取り、一部だけ再署名する解釈は採らなかった。
4. 足りなかった情報・検証手段: `agent-gh` から `agent-gh-resign` へ push 前のリモート SHA を渡す既存経路が無かったため、pre-push フックの入力行を一時ディレクトリに残す方法を追加した。conductor-watch のキュー置き場は `docs/agents/grokbot-runbook.md` の `/tmp/pelway-board-queue/` を正本として確かめた。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「手順 4」に「対象が push 後処理のときは、再現テストで成功後の ref 更新だけでなく失敗時の ref 不変も受け入れ条件ごとに観察する」と足す。
使ったスキル: triage、implement-issue、write-pull-request、pr-watch、`.agents/skills/diagnosing-bugs`（disk full の切り分けに相当する再現確認）
## 実装者メモ（round 2）
対象 head: c50834c3ceb571ddcd18a7cb1815f142f4552847
1. 詰まった箇所: `scripts/tests/agent-gh.test.sh` の偽の git は upstream も pre-push の入力も返さないため、fallback で upstream を引く実装に変えた時点で既存の照会回数が 1 回から 2 回に変わった。実装側の照会と `agent-gh-resign` 側の照会を分けてコメントし、回数の期待を直した。
2. 曖昧だった文: 「upstream fallback でも base を渡し、その経路で最終状態が署名付きになることを確かめる回帰試験にする」（PR #877 の Devin レビュー must-fix）。
3. 仮定と解釈: upstream fallback は upstream の追跡ブランチを対象にするが、`git push origin` のように remote だけが明示されたときは upstream 側の remote 名より明示された remote を優先すると解釈した。base を pre-push の入力から引けないときは署名せず従来どおり fail-closed に残す解釈を選んだ。email の照合は `agent-gh` が git commit に使う email を `PELWAY_AGENT_PUSH_EMAIL` で渡す形にし、値が無い直接実行では照合できないコミットとして署名しない解釈を選んだ。nit の `agent-gh-resign.test.sh:212` のコメントは、現在の処理が巻き戻しではなく元ブランチの付け替えであるため直した。
4. 足りなかった情報・検証手段: `push.default` のすべての値と upstream remote が push 先と違う組み合わせを実機で網羅する検証は無い。round 2 の回帰試験は upstream が `origin/agent/upstream-fallback` の通常形で、refspec を省いた push の最終状態が署名付きになることを確かめるに留めた。
5. 改善案: `scripts/tests/agent-gh.test.sh` の偽の git が upstream と pre-push の入力を模擬できるようにし、fallback で `agent-gh-resign` に渡る remote・branch・base を単体試験でも直接確かめられるようにする。
使ったスキル: implement-issue、write-pull-request、ja-text-communication
## 実装者メモ（round 3）
対象 head: 5e922fa193fd25d79c509974bda3174327de8d8d
1. 詰まった箇所: `scripts/tests/agent-gh-resign.test.sh` の偽の graphql は差分を忠実に再現するため、tree 照合の失敗分岐を試験できなかった。`CORRUPT_TREE=1` のときだけ余分な blob を index に足す注入を偽の graphql に追加し、実装側の検査に届く形にした。
2. 曖昧だった文: 「この行がこの PR の差分（merge-base から head まで）に含まれるかを確かめる」（GLM のレビューに対する開発リードの指示）。
3. 仮定と解釈: `git merge-base origin/main HEAD`（`b4ad5cb58540b28aa7364c72007f85c2e299f89c`）からの diff に `scripts/conductor-watch.sh` の `reason` 検査が含まれることを確かめたため、この PR で直す範囲と解釈した。GLM の must-fix 2 の本文が同じ種類として挙げる署名済み・署名なし混在と base 非直結の 2 gate も、同じ round で試験を足す範囲と解釈した。`push -f` の再現は GitHub ではなくテスト用のローカル bare remote に限定した。
4. 足りなかった情報・検証手段: 実 GitHub の createCommitOnBranch が tree を崩す失敗は再現できないため、確認は mock への注入まで。混在と base 非直結はローカル git のオブジェクト関係で再現した。
5. 改善案: `scripts/tests/agent-gh-resign.test.sh` の偽の graphql に注入スイッチの一覧をコメントで置き、failure gate ごとに対応する注入の有無を追いやすくする。
使ったスキル: implement-issue、write-pull-request、ja-text-communication
## 実装者メモ（round 4）
対象 head: ed391dd1d06384e0a7fbce489d8750cfe11afa80
1. 詰まった箇所: GLM の must-fix が前提にした `git push HEAD` と `git push <branch>` は、git 2.56.1 ではどちらも remote として解釈されて push 自体が終了コード 128 で失敗した（`fatal: 'HEAD' does not appear to be a git repository`）。そのため「この形で最終状態が署名付きになる」回帰試験は実物の git では成立しない。
2. 曖昧だった文: 「`dev git push HEAD` や `dev git push <branch>` の形で最終状態が署名付きになる回帰試験を足す」。
3. 仮定と解釈: 実物では成立しない形でも、位置引数を remote と決め打ちしない防御は入れる。回帰試験は、成立する 1 位置引数の形 `dev git push origin` で最終状態と mutation 1 件を確かめ、upstream fallback の既存試験にも mutation 1 件を足した。`HEAD`・ブランチ名の形は git が拒否することを worklog とラウンドサマリーに書く。
4. 足りなかった情報・検証手段: 偽の `agent-gh.test.sh` は push-input を作らず upstream も返さないため、この取り違えが resign に届く経路を単体試験で再現できない。実 GitHub ではなくローカル bare remote で確かめた。
5. 改善案: `push_targets` の引数解析を小さな helper に切り、remote 判定・upstream fallback・push-input 照合を実物の git なしでも組み合わせて試せる形にする。
使ったスキル: implement-issue、write-pull-request、ja-text-communication

## 実装者メモ（round 5）
対象 head: a19f805f2f534d33d7e41dc3f0449cd1a04f7fe3
1. 詰まった箇所: fallback の実 push repository は upstream だけでは決まらず、`--repo` と `remote.pushDefault` を見る必要があった。
2. 曖昧だった文: 「upstream remote と一致すると確かめられるときだけ base 付きで呼ぶ」。
3. 仮定と解釈: `--repo` が登録済み remote 名と一致しない URL などは解決できないものとして base を渡さない。`remote.pushDefault` が無ければ refspecless push の既定は upstream remote と解釈した。refs/replace は再現対象の内容を変えないよう、resign 内の git 呼び出し全体で無効化する。
4. 足りなかった情報・検証手段: fake git は実際の push を行わないため、remote 不一致の negative test は GitHub API 0 回を確かめる形。replace fixture はローカル bare remote で最終内容を確かめた。
5. 改善案: push repository 解決を git の実装に近い形で helper に切り出し、URL 正規化も試験する。
使ったスキル: implement-issue、write-pull-request、ja-text-communication
## 実装者メモ（round 6）
対象 head: a0a310e198a8c9960f818c0daf4bb4bba049d2f9
1. 詰まった箇所: GitHub の ref 更新 API には期待する現在値を条件にする lease が無い。PATCH 直前の再読込だけでは race が残るため、元ブランチの付け替えは `git push --force-with-lease=refs/heads/<branch>:<remote_head>` に変えた。
2. 曖昧だった文: 「pre-push が Git から受け取る remote 引数を使うか、Git と同じ優先順位で解決する」。
3. 仮定と解釈: pre-push の入力には ref 更新行だけで remote 引数は残らないため、Git と同じ優先順位（コマンド行の repository、`--repo`、`branch.<branch>.pushRemote`、`remote.pushDefault`、upstream）で解釈する方を取った。URL や未登録名は upstream の追跡 ref と対応付けられないため確定できず、base を渡さない。`--repo` より位置引数の repository を優先する。
4. 足りなかった情報・検証手段: remote 解決の negative test は upstream 側に関係ない署名なしコミットを置いた実物の git remote で行い、誤って upstream を選ぶ旧実装だけが API を呼ぶことを red-check で確かめた。lease の race はローカル bare remote で mock graphql から並行 push を注入し、実物の git の lease 拒否を通した。実 GitHub の挙動そのものではない。
5. 改善案: push repository 解決を独立 helper に切り、URL 正規化の表も試験する。付け替え後の tree 再検証は `FETCH_HEAD^{tree}` を読む形に分けて見直す。
使ったスキル: implement-issue、write-pull-request、ja-text-communication

## 実装者メモ（round 7）
対象 head: a81ee51ab44c2434165af8410c824e128640abb5
1. 詰まった箇所: pushurl mismatch の fixture では、other 側へ push すると other の追跡 ref にも同じコミットが見え、base 全ゼロでは今回の範囲が空になって URL 検査へ届かなかった。base をブランチ分岐点に固定して再現した。
2. 曖昧だった文: 「実際の push 先と API・fetch 先が一致すると確かめられる場合だけ一時 ref を作る」。
3. 仮定と解釈: `git remote get-url` / `git remote get-url --push` が返す実効 URL を比べ、文字列が違うときは両方から同じ owner/repo を parse できる場合だけ続ける。parse できない相違は fail-closed にし、文字列が同じ local bare remote は従来の `gh repo view` fallback を残す。nit は、318 行目が登録名照合と URL 相違時の扱いを説明できていなかったため直した。
4. 足りなかった情報・検証手段: 実 GitHub で fetch URL と push URL を別リポジトリに向けた挙動は確かめられず、local bare remote と mock API で fail-closed の境界を確かめた。送信 SHA の受け渡しは spy の `agent-gh-resign` で明示・省略の両経路を確かめた。
5. 改善案: GitHub URL の normalize と remote 解決を一つの helper に寄せ、許可する表記の表を試験する。
使ったスキル: implement-issue、write-pull-request、ja-text-communication

## 実装者メモ（round 8）
対象 head: 0f6d2983dcc1e3eb45caeac21fc38ae0f3ddb423
1. 詰まった箇所: 手順 6: 最初に plain `git commit` で実装コミットを作り、push 時に pelway-dev[bot] 以外として拒否された。未 push のコミットを `scripts/agent-gh dev git commit --amend --reset-author` で作り直した。衝突を決定的に再現するため、通常は `secrets.token_hex(8)` の名前を test hook で固定した。
2. 曖昧だった文: 「dir_fd と O_EXCL|O_NOFOLLOW で一時ファイルを作って書き、symlink または FIFO を置いた fixture が上書き・停止なしに拒否されることを試験する」
3. 仮定と解釈: 予測不能な名前と O_EXCL|O_NOFOLLOW の両方が求められていると解釈し、書き込みだけを小さな Python helper に分けた。固定名は `PELWAY_RESIGN_ALERT_TEST_TOKEN` がある試験だけに使い、通常経路では secrets を使う。通知を書けなくても元の付け替え後検証失敗を隠さない従来の戻り値は変えない。
4. 足りなかった情報・検証手段: secrets による実際の名前は衝突させられないため、fixture は test token で一時名を固定し、post-receive で head-mismatch を起こす実経路を使った。red-check では旧実装が test token を持たず、固定名を拒否せず別名のアラートを書くため、上書きそのものではなく拒否経路の不在を示す失敗になった。
5. 改善案: キュー書き込み helper と conductor-watch の dir_fd 検査を共通実装に寄せる。
使ったスキル: implement-issue、write-pull-request、write-issue、ja-text-communication
## 実装者メモ（round 9）
対象 head: 992ef6a3597bcefa5d6fb55a1c95e0569f020be9
1. 詰まった箇所: 手順 4: traversal を再現するには `.resign-alert-x` と `resign-alert-x` を queue に置き、tmp と rename の両方で `..` を通す必要があった。行数上限に収めるため、既存テストの section 見出し前の空白行と長い断言行を詰めた（判定は変えていない）。
2. 曖昧だった文: 「`/`・`.` を含まない `[A-Za-z0-9_-]{1,64}` などのファイル名用の形だけを受け付ける」
3. 仮定と解釈: 「など」は例示ではなく上限付き ASCII 英数・`_`・`-` だけと解釈し、test hook の値だけでなく secrets が返す値も同じ regex で確かめる。不正値では通知を書かず helper を非 0 で終え、呼び出し側は従来どおり警告に留める。
4. 足りなかった情報・検証手段: dir_fd が `..` を止めないことは queue の親に被害ファイルを置く fixture で確かめた。実装前は helper が rc=0 で victim を通知 JSON に置き換え、新しい test は rc=0 と上書きで赤、実装後は非 0 拒否と victim 不変になった。
5. 改善案: alert helper の filename 検証を conductor-watch 側のキュー検証と共通の命名規則に寄せる。
使ったスキル: implement-issue、write-pull-request、ja-text-communication
## 実装者メモ（round 10）
対象 head: b35dc1b67e2e27819898b0126479091ff5b0eb85
1. 詰まった箇所: 手順 4: 通知を書いてから非 0 で終わる実装では、従来の非 0 と victim 不変の断言が通る。red では traversal token だけ安全な名前で書き、replace 後に非 0 へ変える一時 mutant を使い、新しい断言だけが落ちることを確かめた。verify は 1 回目に `core_api_surface_has_no_file_io` がテストの陽性対照ファイルを見て失敗し、同じツリーの再実行で通った。
2. 曖昧だった文: 「`find "$qdir" -maxdepth 1 -type f` が空であること（または公開 `.json` と一時ファイルの両方が無いこと）を断言に足す」
3. 仮定と解釈: queue の初期状態には `.resign-alert-x` と `resign-alert-x` の空 directory だけがあり、file は無いと解釈した。reviewer の案どおり maxdepth 1 の `-type f` が空であることを断言し、公開 `.json`・一時ファイル・その他の file が queue の root に残らないことを確かめる。
4. 足りなかった情報・検証手段: 正しい helper は先に token を拒否するため、この隙間は実装そのものでは再現できない。red ではレビューの想定どおり通知を書いてから非 0 で終わる mutant を一時的に使い、`alert_token_traversal: queue file written` だけで失敗することを確かめた。green は正しい helper に戻して rc=0 を確かめた。
5. 改善案: 通知を書いて失敗する経路を test 側の fixture として用意し、production helper を一時的に書き換えなくても同じ red を確かめられるようにする。
使ったスキル: implement-issue、write-pull-request、ja-text-communication
## 実装者メモ（round 11）
対象 head: e52302b7c27d4370dbd88c316b2191440d7a5015
1. 詰まった箇所: ready 後の CI だけで `resign_lease_race` が落ちた。原因は fixture が bare remote で `git commit-tree` を呼ぶとき author/committer を指定せず、開発者の global config がある環境では並行 push を作れるが CI の identity 無し環境では作れないことだった。mock は `set -e` でないため commit-tree の失敗のまま進み、並行 push が入らず lease が通って元ブランチを上書きした。
2. 曖昧だった文: 「不安定な失敗だと判断したら、根拠（ローカルでの再現の回数と結果、タイミング依存の箇所、CI との環境の差）を報告して止まる」。これはタイミング依存の不安定さではなく、git identity の有無で決まる fixture の環境依存と判断した。
3. 仮定と解釈: 本物の競合検出漏れではなく、並行 push を作る fixture 自体が CI で動いていなかったと解釈した。fixture の commit-tree には専用の `GIT_AUTHOR_NAME`・`GIT_AUTHOR_EMAIL`・`GIT_COMMITTER_NAME`・`GIT_COMMITTER_EMAIL` を渡し、実行環境の global config に依存しないようにした。
4. 足りなかった情報・検証手段: CI の git 版はローカルと同じ 2.56.1 だった。60 回の並行 stress は通常環境ではすべて通ったが、`HOME` を空にして global config を外すと修正前は `rc=0`・元ブランチ上書きで赤、修正後は lease 拒否の `rc=4`・parent 不変で緑になった。完全な test ファイルも同じ identity 無し環境で `ok` まで通した。
5. 改善案: mock fixture でコミットを作るときは identity を必ず fixture 側で固定し、失敗しても処理が進まないよう mock 側でも生成失敗を明示的に拒否する形を検討する。
使ったスキル: implement-issue、diagnosing-bugs、fix-merge-conflicts、ja-text-communication
