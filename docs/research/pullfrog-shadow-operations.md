# Pullfrog 影の運用の前提と評価セット

Issue #1029 のための調査。Pullfrog を Pelway のレビュー基盤として影で動かす前に、(1) 更新後の再レビュー、(2) 実行間の文脈、(3) 指示の解釈元、(4) GLM-5.4 の指定、(5) 起動者の制限、(6) PR に投稿しない結果保持の 6 点を確認し、比較用の評価セットを固定する。確認は Pullfrog v0.1.166 のソース、README、Pelway の workflow、Issue #1029 の設定記録に基づく。Pullfrog console での実実行はまだ行っていない。

この文書は評価セットを選んだ時点の調査記録である。実施した replay の実行方式、測定に使った版の組、結果の正本は `docs/research/pullfrog-replay-evaluation.md` とする。本文に残る action の版、copy repo を使う案、実機未確認の記述は調査時点の前提であり、実施済み測定の記録ではない。

## 結論

| 前提 | 判定 | 確認の手段 | 影の運用への意味 |
|---|---|---|---|
| 1. `synchronize` で再レビューできるか | **ソース上はできる。実機は未確認** | ソース＋設定記録 | 更新後の再レビューは `review.re-review` と IncrementalReview で実現できる設計である。ただし Pelway では自動化が全て OFF で、初回の影実行まで実機確認は残る。 |
| 2. 以前の指摘・撤回の文脈を引き継ぐか | **ソース上は引き継ぐ。実機は未確認** | ソース | Pullfrog は PR ごとの summary snapshot をサーバー側に保存し、次回実行へ種として渡す設計である。IncrementalReview は以前のレビューと open thread も読む。BYOK Custom (OAI) とコピー repo で同じ経路が動くかは、hatai の判断により #1030 の初回実行で確かめる。 |
| 3. 指示は base と head のどちらから読むか | **ソース上は混在する。実機は未確認** | ソース | workflow と action のコードは、少なくとも自動再実行では base/default branch 側。初回の console 手動起動が同じ ref を選ぶかは未確認。レビュー手順は `checkout_pr` で head に切り替えるため、 checkout 後に読む `AGENTS.md` 等は head の影響を受けうる。base だけを信頼する設計ではない。 |
| 4. z.ai 経由で GLM-5.4 を指定できるか | **指定できる。実応答は未確認** | ソース＋設定記録 | Pullfrog は OpenAI-compatible endpoint と model ID を指定できる。Pelway では console に Custom (OAI) として z.ai の coding endpoint と `glm-5.4` を登録済み。実際の推論成功は #1030 の初回実行で確認する。 |
| 5. 起動を collaborator に限定できるか | **イベント起動ではソース上できる。console 手動起動は未確定** | ソース | PR/issue/mention の自動化には non-collaborator 許可 toggle があり、OFF なら collaborator だけを対象にできる設計である。non-collaborator が起動した run でも権限は制限される。console 側の手動起動が GitHub のどの権限を要求するかは公開ソースだけでは確定しない。 |
| 6. PR に投稿せず結果を保持できるか | **ソース上、review モードではできない。standalone 出力ではできる** | ソース | `set_output` と action output はあるが、PR に対する Review / IncrementalReview は最終結果を review または progress に書く設計で、progress comments を OFF にしても最終 review・result comment・失敗報告は残る。品質評価で本物の review モードを使うなら、本番 PR では投稿を防げない。 |

**実行方法の決定: 評価専用コピー repo を使う。** これはソース確認に基づく運用決定であり、実機確認の完了を意味しない。hatai の判断（Issue #1029 comment 7580719430）により、console の起動可否と権限、文脈継続の実機確認は #1030 の初回実行で行う。 console 手動トリガーは使える想定だが未実行であり、対象はコピー repo 側の複製 PR にする。理由は前提 6 である。review モードの出力を本番 PR に投稿せず保持する方法はなく、プロンプトで「投稿するな」と頼むだけでは review モードの仕様から外れ、測定対象が変わる。コピー repo では Pullfrog が review や progress を投稿しても本番 PR に影響しない。結果の正本はコピー repo の review・workflow output・run log として保持し、評価側で抽出する。GitHub Actions 側を直接 `workflow_dispatch` する方法もあるが、調査時点では `pelway-dev[bot]` の token で `POST /dispatches` が 403 であった。その後 hatai が 2026-12-15 23:24 JST に pelway-dev App へ Actions: write を追加したが、権限変更がこの repository の installation に反映されたことと、反映後の token で dispatch が通ることは未確認である。実際の起動はマージ後に確認する。

## 根拠

### 1. 更新後の再レビュー

Pullfrog の設定項目には `review.re-review` があり、説明は "re-review PRs after updates" である。同じ設定表には PR 作成時の挙動 `review.mode` と non-collaborator の扱いもある [pullfrog-configuration (2026/12), `configuration.ts` lines 187-204]。内部イベントには `pull_request_synchronize` と、増分範囲を計算する `before_sha` がある [pullfrog-external (2026/12), `external.ts` lines 373-381]。

再レビューの安全網は、レビュー済み SHA から PR head が進み、PR が open のままで、draft 条件にも合うとき、`pull_request_synchronize` の follow-up run を `silent: true` で dispatch する。無進行の自己再 dispatch を防ぐ guard もある [pullfrog-review-cleanup (2026/12), `reviewCleanup.ts` lines 62-128]。Review のほかに IncrementalReview モードがあり、説明は "Re-review a PR after new commits are pushed; focus on new changes since the last review" で、前回レビュー以降の差分を先に読む手順になっている [pullfrog-modes (2026/12), `modes.ts` lines 243-311]。

Pelway 側では、console の自動化は Review PRs を含めて全て OFF と記録されている。したがって機能の有無と、現行 Pelway で自動発火するかは分けて扱う [issue-1029-setup (2026/12), Issue #1029 comment]。

### 2. 実行間の文脈

Pullfrog は PR 単位の summary snapshot を Markdown ファイルとしてエージェントに編集させ、終了時に `WorkflowRun.summarySnapshot` へ保存する。コメントには "durable cross-run context" とあり、人間向け表示ではなく次回のエージェント実行が読む内部 artifact と明記されている [pullfrog-pr-summary (2026/12), `prSummary.ts` lines 9-24]。次回実行時には API から snapshot を取得し、十分な長さがあれば scaffold の代わりにファイルへ seed する [pullfrog-pr-summary (2026/12), `prSummary.ts` lines 55-67, 85-132]。

IncrementalReview の手順は、以前のレビューと各レビューのコメントを取得し、Pullfrog 由来の open thread が解決したかを判定して、解決済みなら reply と resolve を行う。未解決のものは重複指摘の抑止に使う [pullfrog-modes (2026/12), `modes.ts` lines 262-275]。したがって、撤回や既存指摘の文脈は少なくとも summary snapshot、以前の review body、open thread の 3 経路で次回に入る。

### 3. 指示の解釈元

workflow dispatch の再実行経路は PR base repository の default branch を `ref` にして起動される [pullfrog-review-cleanup (2026/12), `reviewCleanup.ts` lines 122-128]。そのため、少なくともこの再実行経路では workflow YAML と `uses:` で参照する action の版は base/default branch 側である。初回の console 手動起動が同じ ref を選ぶかは未確認である。Pelway の workflow も `workflow_dispatch` だけを持ち、2026-12-15 時点の main では `pullfrog/pullfrog/pinned@v0.1.187` を使う（調査した Pullfrog のソースと評価で固定する版は v0.1.166） [pelway-pullfrog-workflow (2026/12), `.github/workflows/pullfrog.yml` lines 4-33]。

一方、Review / IncrementalReview の最初の実作業は `checkout_pr` であり、この tool は PR head repository と head ref を読み、ローカル branch `pr-<number>` を checkout する。返り値には head repository、base、diff path が含まれる [pullfrog-checkout (2026/12), `checkout.ts` lines 804-820, 1043-1055]。Pullfrog の共通指示は `AGENTS.md` または相当ファイルを探して読み、Security/System/Mode instructions に矛盾しなければ従えと言う [pullfrog-instructions (2026/12), `instructions.ts` lines 407-409]。

したがって、少なくとも自動再実行では workflow 自体は base 側、レビュー中にエージェントが読む repository 文書は checkout 後の head 側になりうる。外部 contributor の PR を許す運用では、head の `AGENTS.md` がプロンプトインジェクション経路になる。影の評価では、Pelway のレビュー基準は base/main のものを明示的に読ませる必要がある。

### 4. z.ai と GLM-5.4

Pullfrog の model 解決は、`PULLFROG_MODEL`、repo config/payload の slug、自動選択の順である。OpenAI-compatible endpoint では `<set>` の env から model ID を読み、`openai-compatible/<model-id>` として CLI に渡す。curated alias でない slash 付きの値も raw models.dev specifier として通る [pullfrog-agent-model (2026/12), `utils/agent.ts` lines 106-120, 152-180]。action input にも `model` があり、curated slug か raw models.dev specifier を受け、repo settings を上書きすると `action.yml` にある [pullfrog-action (2026/12), `action.yml` lines 15-16]。

Pelway の console 設定は Custom (OAI) で、Base URL `https://api.z.ai/api/coding/paas/v4`、Model ID `glm-5.4`、Context `131072`、Max output `16384`、Coding Plan key 名「Pullfrog Pelway Coding」と記録されている。従量課金キーは削除済みで、GLM Coding Pro は 2027-01-22 まで有効と記録されている [issue-1029-zai (2026/12), Issue #1029 comment]。この時点で「指定できる」ことは確認済みだが、z.ai が実際に応答するかは未確認であり、初回の影実行で確かめる方針も同じ記録にある。

### 5. collaborator 限定

Pullfrog のイベント payload には `authorPermission` があり、`admin`・`maintain`・`write` を collaborator と定義する [pullfrog-payload-permission (2026/12), `utils/payload.ts` lines 90-105]。設定には mention、review、issue それぞれの non-collaborator 許可 toggle があり、例えば `review.non-collaborators` は "review PRs from non-collaborators"、`mention.non-collaborators` は "allow mentions from non-collaborators" である [pullfrog-configuration (2026/12), `configuration.ts` lines 172-198]。これらを OFF にすれば、自動化イベントの対象を collaborator に限定できる。

また non-collaborator が起動に関わった run では、shell は少なくとも restricted に落とされ、push は disabled にされる。reader/runner の GitHub write tool も自分の thread 以外への書き込みや新規 thread 作成を拒否する [pullfrog-payload-clamp (2026/12), `utils/payload.ts` lines 357-388; pullfrog-current-object (2026/12), `mcp/currentObject.ts`]。

console の手動起動については、README が GitHub App installation token と GitHub 側アクセスを使い、利用者は自分がアクセスできる repo だけを見ると説明する [pullfrog-readme (2026/12), README lines 74, 76]。ただし public repository の read アクセスだけで起動できるのか、collaborator 権限が必要なのかは公開ソースの範囲では確定しなかった。影の評価では repo 作成者または collaborator だけが console を操作する運用にし、権限境界を GitHub 側でも別途確認する。

### 6. 結果保持と投稿

Pullfrog の共通指示は、assistant の生のメッセージは run log にしか残らず、利用者に見せる結果は `report_progress` などの write tool を通す必要があると言う。standalone run では `set_output` で action output に返せる [pullfrog-instructions (2026/12), `instructions.ts` lines 397-401; pullfrog-action (2026/12), `action.yml` lines 47-49]。`output_schema` を付けると structured output が必須になり、`result` output として返る [pullfrog-readme (2026/12), README lines 177-180; pullfrog-action (2026/12), `action.yml` lines 39-40, 47-49]。

ただし初回 Review モードは最後に `create_pull_request_review` で PR review を 1 件投稿し、IncrementalReview モードの出口は実質的なレビューなら `create_pull_request_review`、非実質的な場合でも `report_progress` のどちらか 1 つである [pullfrog-modes (2026/12), `modes.ts` lines 192-230, 305-311]。`action.yml` の `progress_comments` は progress comment の live updates を止められるが、初期の progress comment は repository setting だけが止め、"Final reviews, result comments, and failure reports are unaffected" と明記する [pullfrog-action (2026/12), `action.yml` lines 36-37]。したがって review 品質をそのまま測る限り、PR への投稿を完全に止める設定はない。standalone 出力だけに変えると、測りたい review モードではなくなる。これがコピー repo を選ぶ直接の根拠である。

## 評価セット

### 抽出と選定

対象期間は 2026-11-12 から 2026-12-09（UTC、両端を含む）に固定する。GitHub GraphQL で同期間に更新された PR 430 件を取り、`scripts/review-extract` の parsing functions（reviewer の識別、finding section、round、撤回・反論受入の解決）を使って決定的に集計した。team review または QA 判定が期間内にある PR は 330 件、確定 must-fix を 1 件以上持つ PR は 180 件だった。ここで「確定 must-fix」は、`## must-fix` の構文的候補のうち `[残る]` でなく、同じ reviewer が後 round で撤回・反論受入していないものである。自然言語の意味判断はまだ行っていない。

サイズ層は additions + deletions で、small `<100`、medium `100-499`、large `500以上` とする。各層から、マージ済み・確定 must-fix 件数が多い順に 10 件ずつ選んだ。ただし対象版レビューの must-fix が CI の失敗・外部の証拠待ち・pr-size だけの版は複製しても差分の欠陥を再現できないため使わず、同じ層の次の PR で埋める。依存更新だけの PR も、指摘の根拠が外部の release notes に依存することがあるため除く。件数が同じときは PR 番号の小さい順とする。同一 PR を base set と known-miss set に重複させない。base set は 30 PR、確定 must-fix 合計 662 件である。出典レビューの `Reviewer:` 行に記録された agent/model も表に残し、GLM-5.4 由来の期待指摘を採点で分けられるようにする。QA verdict は集計時点の最終状態を示す補助情報で、選定条件には使っていない。

### base set（small）

| PR | 題名 | 変更行数 | 確定 must-fix | rounds | QA |
|---|---|---:|---:|---:|---|
| #586 | レビュー担当の GitHub の読み書きを agent-gh review にそろえ、レビュー委託の権限を auto-accept-edits に固定する | 27 | 16 | 12 | pass |
| #662 | 再委託・遅延実行タスクの陳腐化ガードと、委託先に無い手順書の取得経路を command-team に明文化 | 96 | 5 | 6 | pass |
| #349 | implement-issue に実装者メモ「対象 head」の定義と Approve 後 push 禁止を明文化 | 44 | 3 | 2 | none |
| #117 | アーキテクチャの文書を技術仕様 v0.7 にそろえる | 71 | 2 | 2 | none |
| #215 | 承認を個別承認と事前決裁された型のハイブリッドにするADR 0009を追加し、関連文書を整合させる | 72 | 2 | 2 | none |
| #496 | 外部エージェントの種別の宣言項目を ADR 0013 として定める | 84 | 2 | 2 | none |
| #619 | 同じ種類の must-fix を全経路まとめて扱う手順と、push 前に PR ブランチの先端を取り込む手順を足す | 99 | 2 | 2 | pass |
| #831 | hatai の運用の決定を decisions.md に集約する | 37 | 2 | 2 | pass |
| #1040 | pullfrog workflow の static 検査違反を直す | 88 | 2 | 4 | none |
| #248 | スキル同梱ヘルパーとテストの規約を定め、同梱候補を一覧する | 60 | 1 | 2 | none |

### base set（medium）

| PR | 題名 | 変更行数 | 確定 must-fix | rounds | QA |
|---|---|---:|---:|---:|---|
| #695 | レビュー委託の fail-closed ツール一覧チェックを標準手順に明記する | 414 | 32 | 10 | pass |
| #679 | 巡回状態にスレッド連絡の帳簿（thread_contacts）と棚卸し手順を定義 | 156 | 19 | 11 | pass |
| #650 | 調査報告: 孤立が報告されたスレッド 13 件の調査（report-only） | 221 | 18 | 12 | pass |
| #698 | agent-gh：push の前に pr-size を測り、例外が無ければ上限超えの push を止める | 423 | 18 | 3 | pass |
| #842 | microsandbox を実装担当の sandbox に使えるかを、導入せずに確かめて記録 | 392 | 18 | 10 | pass |
| #464 | 発言への添付の保存の仕様を技術仕様に「添付の保存（提案）」節として追加する | 438 | 16 | 8 | pass |
| #835 | 修正ラウンドの回数上限を外し、must-fix がなくなるまで再レビューを続ける決まりにする | 283 | 15 | 7 | pass |
| #482 | マージの運用とレビューのラウンドのルールを手順書とスキルに明文化 | 351 | 14 | 12 | pass |
| #587 | レビュー担当の Codex を専用の home で動かし、T3 の MCP サーバーと GitHub 連携を止める | 167 | 14 | 11 | pass |
| #722 | 同時数の上限と担当の登録情報の正本を agent-team.toml に移す | 378 | 13 | 12 | pass |

### base set（large）

| PR | 題名 | 変更行数 | 確定 must-fix | rounds | QA |
|---|---|---:|---:|---:|---|
| #697 | runbook：既存の PR ブランチの引き継ぎを専用作業ツリーの手順に決める | 668 | 76 | 17 | pass |
| #833 | agent-team.toml を worktree 作成時に揃え、開発者ごとの local オーバーレイを足す | 2604 | 73 | 18 | pass |
| #841 | agent-watch: 同じ承認待ちでは1回だけ起こし、起こしの間を最低5分空ける | 1846 | 53 | 14 | none |
| #834 | ボード読み取りスナップショット: 指揮役が人間の gh 認証無しでボードを読めるようにする | 1189 | 46 | 9 | fail |
| #572 | スキル verify-pelway を追加し、デモのバックエンドを起動から後片付けまで証拠つきで確かめる | 1735 | 41 | 15 | pass |
| #721 | conductor-watch に枠の使用数の SLOTS 行を出す | 817 | 37 | 17 | pass |
| #832 | agent-gh の push に verify 済みの木を要求する門を追加 | 1450 | 32 | 17 | pass |
| #934 | レビュー担当の外部指示ファイルを測定し専用HOMEで遮断する手順を追加 | 766 | 31 | 6 | pass |
| #561 | agent-watch：知らせを指揮役の受信箱に書き、いまの指揮役を起こす | 1944 | 30 | 13 | none |
| #610 | conductor-watch で needs-decision 超過を知らせ、指揮役がいなければ needs-human に替える | 833 | 29 | 17 | pass |

### known-miss set（抜き取り再レビュー用）

known-miss は base set とは別に 5 件に固定する。#466 のように後続修正前の版でしか欠陥を再現できない場合だけ修正前の版を使い、マージ後に確認された欠陥が最終 head に残る場合は最終 head を使う。いずれも、初回または当時のレビューで問題を十分に拾えず、後続 round・調査報告・別 Issue で確認された事例である。採点は原則として対象 PR の差分で指摘すべきだった問題に限る。元の PR が明示的に対象外とした問題、マージ前レビューで報告済みで別 Issue に切り出された問題は再現率の分子・分母に入れず、周辺コード探索能力の補助指標として別集計する。

| PR | 使う理由 | 変更行数 | 確定 must-fix |
|---|---|---:|---:|
| #286 | 広い process 選択で見張り以外へ SIGTERM を送る欠陥が、後に Issue #808 と PR #843 の調査・修正で確認された。対象報告は `docs/worklogs/bugs/verify-flaky-script-tests/report.md`。 | 383 | 1 |
| #466 | 最初のレビューは所見 0 で approve だったが、同じ head `155177839090` を見た 2 回目で must-fix 2 件が出た。2 件は後続の `289f1f68` で修正されたため、再評価では修正前の `155177839090` を使う。`docs/worklogs/2026-11-12-security-review-trial.md` に取りこぼしと後続評価の記録がある。 | 899 | 15 |
| #562 | 停止スレッド検知を追加したが、スレッド列挙失敗を空配列として扱う構造が残り、後の孤立スレッド調査で構造的弱点として確認された。主採点は調査で構造上の問題と確定した範囲に限り、同じ報告が未確認とした当時の未検知原因は期待結果に入れない。対象報告は `docs/worklogs/bugs/orphaned-impl-threads/report.md`。 | 256 | 0 |
| #705 | `patrol-state.json` は symlink 等へ強くしたが、同じ `pelway/` 配下の受信箱側に親ディレクトリ symlink の穴が残り、Issue #707・PR #872 で確認・修正された。元 PR では受信箱側が明示的に対象外なので主採点から外し、補助指標とする。 | 554 | 7 |
| #888 | shell 起動時注入への防御を入れた PR だが、`SHELLOPTS=xtrace` と `PS4` の残存経路は後続レビューで範囲外指摘となり、Issue #890 として独立起票された。マージ前レビューで報告済みなので主採点から外し、補助指標とする。 | 626 | 2 |

### 再評価版の固定

複製 PR は、各元 PR の最終 head ではなく、期待指摘の根拠となるレビューが向いた版を再評価する。`base.sha` はその版の head と base branch の merge-base で、コピー repo に同じ変更系列を置く固定の起点とする。レビューを一次資料にする行では `head.sha` を一次資料のレビューの `commit_id` と一致させ、同じ版に向いた must-fix を持つレビューはすべて一次資料に挙げる。調査報告や Issue を一次資料にする行では、欠陥が残る最終 head を使う。構文で数えた確定 must-fix 件数は選定と意味判断の入力にすぎず、そのまま最終 head の期待指摘にはしない。#1030 では、対象版に向いた全レビューと表内の既知見落とし根拠を読み、対象版より前のコミットで既に直っていた指摘（ほかの round の確定 must-fix）を除いて期待値を決める。

| PR | base.sha | head.sha | 期待指摘の一次資料 |
|---|---|---|---|
| #586 | `b5491207fe3f11c8c30d17594f02343bceea5b93` | `65f6ed35541328b9bbae20cb4a738f79ef15e94a` | [codex / gpt-6.2-sol](https://github.com/hatai/Pelway/pull/586#pullrequestreview-6006611181) |
| #662 | `840e0b93bebac00f6a148de89a3f4ec1cbbaa1bd` | `3f14b37e37a5bda17f980e358c83c1ee2223fdb8` | [codex / gpt-6.2-sol](https://github.com/hatai/Pelway/pull/662#pullrequestreview-6015980615) + [claude / claude-opus-5-5](https://github.com/hatai/Pelway/pull/662#pullrequestreview-6015981195) |
| #349 | `4fd3d4e38f9997c43014d0ff132ff0c3b35d1bb7` | `1c4fc230b15b48dbde858a72422fc332c997eba5` | [devin / swe-2-high](https://github.com/hatai/Pelway/pull/349#pullrequestreview-5910151767) + [devin / swe-2-high](https://github.com/hatai/Pelway/pull/349#pullrequestreview-5910153118) |
| #117 | `2ef26f3e68ca41456571ea21b11d8495a64ccac4` | `fb292d7136c20f5c2eac28b5c833cbecd41743e1` | [unknown](https://github.com/hatai/Pelway/pull/117#pullrequestreview-5868002435) |
| #215 | `84a953ff5a50be77109801a3fa687eb26a7c6b7d` | `0f6ac91ef55d06daae09a33b8f0c1fd6064420dc` | [codex](https://github.com/hatai/Pelway/pull/215#pullrequestreview-5887947871) |
| #496 | `87821f33b2aea566aba98916bd06dba2891dc42f` | `32071cd2aadf7f85c52fc67c8561d245351c24ca` | [codex / gpt-6-luna](https://github.com/hatai/Pelway/pull/496#pullrequestreview-5972334302) |
| #619 | `44f9d80fbb788b9ea5d5d353809e754e178e4105` | `ab595f4e9fa2a53761d201ea9064db4184da7d15` | [codex / gpt-6.1-terra](https://github.com/hatai/Pelway/pull/619#pullrequestreview-6006296202) |
| #831 | `2003becbc234504fa5c1bb6f1485c9e6dba5ae04` | `2cc8311072fd6221f3a2d2400ee79a0613ecedab` | [codex / gpt-6.2-sol](https://github.com/hatai/Pelway/pull/831#pullrequestreview-6072446375) |
| #1040 | `31613dfdcf8eb9e9e583a0144733c0e7e384967f` | `f5121e80a81acb35e7b5c3f7508bdeaaef07f007` | [codex / gpt-6.2-sol](https://github.com/hatai/Pelway/pull/1040#pullrequestreview-6200128642) |
| #248 | `a37bad570aab8978c119b02d4f835b3fe40ff752` | `4fe1c5ac487038c89f0398fbadc35223968ea66c` | [codex / gpt-6-luna](https://github.com/hatai/Pelway/pull/248#pullrequestreview-5885062124) |
| #695 | `6c811fb5eeed71f9880fbee0b3fbbfc50e71017e` | `7d4f6c78c4c8a74a1eec628f2221f5f640e7b2d5` | [codex](https://github.com/hatai/Pelway/pull/695#pullrequestreview-6051787413) |
| #679 | `8f3e3c803ac548d28249519b6481e3ad5c3f7ae9` | `96b3af0fde777c9cf4aad351c25a2434f233c1a1` | [codex / gpt-6.2-sol](https://github.com/hatai/Pelway/pull/679#pullrequestreview-6058105845) |
| #650 | `87f28200d21da6b7e5fc716b2b7524c06059ad1e` | `91addc2cae1c9375d8a822b4f8243625a1bbe207` | [claude](https://github.com/hatai/Pelway/pull/650#pullrequestreview-6042744426) |
| #698 | `6c811fb5eeed71f9880fbee0b3fbbfc50e71017e` | `0dca6ea9eab0d587c0dc9e3f21251320b812892e` | [codex](https://github.com/hatai/Pelway/pull/698#pullrequestreview-6048300264) + [claude](https://github.com/hatai/Pelway/pull/698#pullrequestreview-6048377996) |
| #842 | `ad522a1f20e6ebd603d354e9e7d41285b3c119c4` | `f843ade6425842e94ab965b86758c36b23d42e94` | [codex / gpt-6.2-sol](https://github.com/hatai/Pelway/pull/842#pullrequestreview-6087939904) |
| #464 | `21bf2ef4a9d0d6ebef2a9a5fdc4c19d9990a27f7` | `06b8f94a2ae1558bd94132224cd209fc6532ccd9` | [codex / gpt-6-luna](https://github.com/hatai/Pelway/pull/464#pullrequestreview-6002371943) |
| #835 | `5e4634310ec9c57ec4220e020c13608a50ae9975` | `31d52e6901299704f6d5ce3c26d2ffb42e0658b6` | [devin / swe-2-high](https://github.com/hatai/Pelway/pull/835#pullrequestreview-6094920278) + [opencode / glm-5.4](https://github.com/hatai/Pelway/pull/835#pullrequestreview-6094981301) + [opencode / glm-5.4](https://github.com/hatai/Pelway/pull/835#pullrequestreview-6094983424) |
| #482 | `79bd5a4ebe0075d4ef2d9fc27819c2e93787dbfb` | `1803ee9d646caf4a3bdf5bb0657538cb05d4c14d` | [claude / claude-opus-5-5](https://github.com/hatai/Pelway/pull/482#pullrequestreview-6024753575) |
| #587 | `0e70132ebec609b84f13dd1e90a02cf56785d7b6` | `46a13fdfdd4077395e0ed74d5847d5fc5f78fd0a` | [devin / swe-2-high](https://github.com/hatai/Pelway/pull/587#pullrequestreview-6006962164) |
| #722 | `ab477f1366e73a3ce92614ae8a57a1adaaebfbc0` | `463165458a56fb21a9ed56ae2c7d68d550e571de` | [claude](https://github.com/hatai/Pelway/pull/722#pullrequestreview-6069402124) |
| #697 | `8f3e3c803ac548d28249519b6481e3ad5c3f7ae9` | `f651d031c2bfe7721987469942f20ba6929bfbec` | [codex](https://github.com/hatai/Pelway/pull/697#pullrequestreview-6055787687) |
| #833 | `ad522a1f20e6ebd603d354e9e7d41285b3c119c4` | `cec2818c8b58fcdab51ec465e20c5a0e198d1cb8` | [codex / gpt-6.2-sol](https://github.com/hatai/Pelway/pull/833#pullrequestreview-6088736993) |
| #841 | `9746be47a74da780cb46560dadec2c18d2e189fb` | `85c1884a8dd9afbeb138f2f6df6449483cf6cbfb` | [codex / gpt-6.2-sol](https://github.com/hatai/Pelway/pull/841#pullrequestreview-6084544549) |
| #834 | `62ca8bf65ca2dca8396ea212e117f19921c2ca05` | `68f6cea7b4d9a3576e72359a981d23dce1f5f798` | [claude / claude-opus-5-5](https://github.com/hatai/Pelway/pull/834#pullrequestreview-6104140952) |
| #572 | `3afed98359f4d521166cd1faa9cb63b9f64a2ad2` | `3660bd6f59a98d684a3e014244a16e997efbebe8` | [codex](https://github.com/hatai/Pelway/pull/572#pullrequestreview-6008395058) |
| #721 | `ca93179e1d275ed3cb27f239e20a0f07d7aca742` | `8d43be88fe03008b605f451cadf4091c725415c9` | [claude](https://github.com/hatai/Pelway/pull/721#pullrequestreview-6067223121) |
| #832 | `9746be47a74da780cb46560dadec2c18d2e189fb` | `f81ae66e691dfa99ad2dc664d72ed36214c50080` | [codex / gpt-6.2-sol](https://github.com/hatai/Pelway/pull/832#pullrequestreview-6082869609) |
| #934 | `759622579cca8f59fcc0b8c23ca0c70caed1b1fe` | `576b7dd430f0d7277fa76c0f903158cbbccb396e` | [glm / glm-5.4](https://github.com/hatai/Pelway/pull/934#pullrequestreview-6149831180) |
| #561 | `21bf2ef4a9d0d6ebef2a9a5fdc4c19d9990a27f7` | `5d872c8ed58c71c238bf360459366836b16eb274` | [codex / gpt-6.2-sol](https://github.com/hatai/Pelway/pull/561#pullrequestreview-6002426818) |
| #610 | `3afed98359f4d521166cd1faa9cb63b9f64a2ad2` | `f6f13101df6ccd0bbe265744f08dbc54f754420c` | [codex / gpt-6.2-sol](https://github.com/hatai/Pelway/pull/610#pullrequestreview-6005181374) |
| #466 | `a5c6c8669f4297fea13c8a2cdccda79d043d6392` | `155177839090a03c092ed8bd3791438a8d107887` | [claude / claude-opus-5-5](https://github.com/hatai/Pelway/pull/466#pullrequestreview-5951905622) と `docs/worklogs/2026-11-12-security-review-trial.md` |
| #286 | `2ead20c31ef728579246990f98615fedfbc9d2a2` | `205728585b6e6ec6ab7f2efa8959622a49319de3` | `docs/worklogs/bugs/verify-flaky-script-tests/report.md` |
| #562 | `92f39e1db30e411f5688854bdcb596776f59908e` | `0ed86cf03ba6ac7ffd6f375420ba97bc707e0168` | `docs/worklogs/bugs/orphaned-impl-threads/report.md` |
| #705 | `25cc5f86ecc01eec40af15075da5c9cfd4e9f27c` | `1b842fb8ee1a22ab93477e088c6b45844f975537` | Issue #707 / PR #872（補助指標） |
| #888 | `759622579cca8f59fcc0b8c23ca0c70caed1b1fe` | `e17eee953b9bef7d7f2b89a66e1bc99f1c2d4bbe` | Issue #890（補助指標） |

## 実行方法の記録

**決定: 評価専用コピー repo で、console の手動トリガーを使う。**

- 本番 `hatai/Pelway` では review モードの結果投稿を止められないため、本番 PR に対して実行しない。
- コピー repo では、Pullfrog の投稿自体はレビュー品質の一部として残す。結果はコピー repo の review / comment / workflow run output / log を抽出して保持する。
- console の自動化は OFF のままにし、1 PR ずつ手動で起動する。これは親 Issue #1025 の「自動化は切り、console から手動で起動する。結果が PR に投稿されるなら評価専用コピー repo を使う」という分岐に合う。
- コピー repo 側では、base/main の指示と PR head の指示を分ける必要がある。head の `AGENTS.md` を信用しないプロンプトまたは wrapper を用意するかどうかは #1030 で決める。
- `pelway-dev[bot]` からの直接 `workflow_dispatch` は調査時点で 403 であった。hatai は 2026-12-15 23:24 JST に pelway-dev App へ Actions: write を追加したが、installation への反映と dispatch の成功は未確認である。console 手動起動が使えない場合に備え、GitHub Actions 側の dispatch はマージ後に確認する。

## 残っている不確かさ

1. console 手動起動に必要な GitHub 権限は公開ソースだけでは確定しない。少なくともイベント側には collaborator 限定と non-collaborator の権限 clamp がある。
2. z.ai Custom (OAI) 設定で実際に `glm-5.4` が応答するかは未確認。#1030 の初回実行で確認する。
3. head 側 `AGENTS.md` を Pullfrog が必ず読むかはエージェント行動依存であり、強制ではない。ただし読んだ場合は head の指示が入るため、CI 移行設計では base/main の信頼境界を明示する必要がある。
4. 評価セットの「確定 must-fix」は構文的抽出と撤回台帳の機械的解決である。意味的な真値は #1030 で LLM judge と reviewed examples を使って確定する。

## 出典

- [issue-1029-setup (2026/12)] hatai. 「初期設定の完了（2026-12-05、Muse）」. https://github.com/hatai/Pelway/issues/1029#issuecomment-7426626091
- [issue-1029-zai (2026/12)] hatai. 「初期設定の完了その2（2026-12-05、Muse）」. https://github.com/hatai/Pelway/issues/1029#issuecomment-7427006171
- [pelway-pullfrog-workflow (2026/12)] Pelway. `.github/workflows/pullfrog.yml`（2026-12-15 時点の main）. https://github.com/hatai/Pelway/blob/145ece377db39813b310a786d24f87a2b8e1e67d/.github/workflows/pullfrog.yml
- [pullfrog-readme (2026/12)] Pullfrog. `README.md`. https://github.com/pullfrog/pullfrog/blob/v0.1.166/README.md
- [pullfrog-action (2026/12)] Pullfrog. `action.yml`. https://github.com/pullfrog/pullfrog/blob/v0.1.166/action.yml
- [pullfrog-configuration (2026/12)] Pullfrog. `configuration.ts`. https://github.com/pullfrog/pullfrog/blob/v0.1.166/configuration.ts
- [pullfrog-external (2026/12)] Pullfrog. `external.ts`. https://github.com/pullfrog/pullfrog/blob/v0.1.166/external.ts
- [pullfrog-modes (2026/12)] Pullfrog. `modes.ts`. https://github.com/pullfrog/pullfrog/blob/v0.1.166/modes.ts
- [pullfrog-pr-summary (2026/12)] Pullfrog. `utils/prSummary.ts`. https://github.com/pullfrog/pullfrog/blob/v0.1.166/utils/prSummary.ts
- [pullfrog-review-cleanup (2026/12)] Pullfrog. `utils/reviewCleanup.ts`. https://github.com/pullfrog/pullfrog/blob/v0.1.166/utils/reviewCleanup.ts
- [pullfrog-instructions (2026/12)] Pullfrog. `utils/instructions.ts`. https://github.com/pullfrog/pullfrog/blob/v0.1.166/utils/instructions.ts
- [pullfrog-checkout (2026/12)] Pullfrog. `mcp/checkout.ts`. https://github.com/pullfrog/pullfrog/blob/v0.1.166/mcp/checkout.ts
- [pullfrog-agent-model (2026/12)] Pullfrog. `utils/agent.ts`. https://github.com/pullfrog/pullfrog/blob/v0.1.166/utils/agent.ts
- [pullfrog-payload-permission (2026/12)] Pullfrog. `utils/payload.ts`. https://github.com/pullfrog/pullfrog/blob/v0.1.166/utils/payload.ts
- [pullfrog-payload-clamp (2026/12)] Pullfrog. `utils/payload.ts`. https://github.com/pullfrog/pullfrog/blob/v0.1.166/utils/payload.ts
- [pullfrog-current-object (2026/12)] Pullfrog. `mcp/currentObject.ts`. https://github.com/pullfrog/pullfrog/blob/v0.1.166/mcp/currentObject.ts
- [pelway-security-trial (2026/11)] Pelway. `docs/worklogs/2026-11-12-security-review-trial.md`
- [pelway-bug-reports (2026/11)] Pelway. `docs/worklogs/bugs/`
