# Issue #752 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: コメント本文の長さをバイト数や UTF-16 の単位で数え、絵文字・国旗・結合文字を含む 4000/4001 コードポイントの境目を誤る。
  確かめ方: `client/packages/core/src/contract.test.ts` を `cd client && bun test packages/core` で実行し、Rust と同じ入力と期待値で確かめる。
- 失敗の筋（PR 3 の範囲）: IME 変換中の Enter・Esc を送信・取り消しへ誤って結び付ける、またはメンション候補一覧が開いている間の優先順位を誤る。
  確かめ方: `client/packages/core/src/input.test.ts` を同じコマンドで実行し、QA-APR-01・QA-MEN-01 の表で確かめる。
- 失敗の筋: 承認の確認で新しい冪等キーを作る、確認間隔を誤る、409/422 後に自動再送する、コメント欄の読み取り専用の条件を誤る。
  確かめ方: `client/packages/core/src/approval.test.ts` を同じコマンドで実行し、Rust の状態機械の試験と同じ系列で確かめる。
- 失敗の筋（PR 2 の範囲）: 判断待ちの一覧の絞り込み・並び順・`wait_ms`、確定時の版、同じ選択の冪等リプレイ、別選択の拒否を誤る。
  確かめ方: `client/packages/core/src/decision.test.ts` を同じコマンドで実行し、Rust の判断待ちの盤の単体試験と同じ系列で確かめる。
- 失敗の筋: `packages/core` が DOM・Electron・`packages/contracts` 以外の workspace の包みを import してしまう。
  確かめ方: `git grep -n -E "from ['\"](@pelway/(ui|tokens|i18n|desktop)|electron)" client/packages/core` が何も出さないこと。

## 失敗の筋（最終）

- 失敗の筋: コメント本文の長さをバイト数や UTF-16 の単位で数え、絵文字・国旗・結合文字を含む 4000/4001 コードポイントの境目を誤る。
  確かめ方: `client/packages/core/src/contract.test.ts` を `cd client && bun test packages/core` で実行し、Rust と同じ入力と期待値で確かめる。
- 失敗の筋（PR 3 の範囲）: IME 変換中の Enter・Esc を送信・取り消しへ誤って結び付ける、またはメンション候補一覧が開いている間の優先順位を誤る。
  確かめ方: `client/packages/core/src/input.test.ts` を同じコマンドで実行し、QA-APR-01・QA-MEN-01 の表で確かめる。
- 失敗の筋: 承認の確認で新しい冪等キーを作る、確認間隔を誤る、409/422 後に自動再送する、コメント欄の読み取り専用の条件を誤る。
  確かめ方: `client/packages/core/src/approval.test.ts` を同じコマンドで実行し、Rust の状態機械の試験と同じ系列で確かめる。
- 失敗の筋（PR 2 の範囲）: 判断待ちの一覧の絞り込み・並び順・`wait_ms`、確定時の版、同じ選択の冪等リプレイ、別選択の拒否を誤る。
  確かめ方: `client/packages/core/src/decision.test.ts` を同じコマンドで実行し、Rust の判断待ちの盤の単体試験と同じ系列で確かめる。
- 失敗の筋: `packages/core` が DOM・Electron・`packages/contracts` 以外の workspace の包みを import してしまう。
  確かめ方: `git grep -n -E "from ['\"](@pelway/(ui|tokens|i18n|desktop)|electron)" client/packages/core` が何も出さないこと。

## 失敗の筋（round 2 の最終）

- 失敗の筋: コメント本文の長さをバイト数や UTF-16 の単位で数え、絵文字・国旗・結合文字を含む 4000/4001 コードポイントの境目を誤る。
  確かめ方: `client/packages/core/src/contract.test.ts` を `cd client && bun test packages/core` で実行し、Rust と同じ入力と期待値で確かめる。
- 失敗の筋: JavaScript の `replace` の置換記号や JavaScript・Rust の空白集合の違いで、経路生成とコメント検査が Rust の契約とずれる。
  確かめ方: `client/packages/core/src/contract.test.ts` の置換記号を含む ID・U+0085・U+FEFF の試験と、`client/packages/core/src/approval.test.ts` の保存要求の有無で確かめる。
- 失敗の筋: 承認の確認で新しい冪等キーを作る、確認間隔を誤る、409/422 後に自動再送する、コメント欄の読み取り専用の条件を誤る。
  確かめ方: `client/packages/core/src/approval.test.ts` を同じコマンドで実行し、Rust の状態機械の試験と同じ系列で確かめる。
- 失敗の筋: `packages/core` が DOM・Electron・`packages/contracts` 以外の workspace の包みを import してしまう。
  確かめ方: `git grep -n -E "from ['\"](@pelway/(ui|tokens|i18n|desktop)|electron)" client/packages/core` が何も出さないこと。

## 失敗の筋（PR 2 round 1 の最終）

- 失敗の筋: JavaScript の `trim()` と Rust の `str::trim()` の空白集合の違いで、判断待ちの論点や選択肢本文の空欄判定がサーバーとずれる。
  確かめ方: `client/packages/core/src/decision.test.ts` の U+0085・U+FEFF の入力で、作成の成否と台帳に残らないことを確かめる。
- 失敗の筋: 判断待ちの一覧の絞り込み・並び順・`wait_ms`、確定時の版、同じ選択の冪等リプレイ、別選択の拒否を誤る。
  確かめ方: `client/packages/core/src/decision.test.ts` を `cd client && bun test packages/core` で実行し、Rust の判断待ちの盤の単体試験と同じ系列で確かめる。
- 失敗の筋: `packages/core` が DOM・Electron・`packages/contracts` 以外の workspace の包みを import してしまう。
  確かめ方: `git grep -n -E "from ['\"](@pelway/(ui|tokens|i18n|desktop)|electron)" client/packages/core` が何も出さないこと。

## 実装者メモ（round 1）

対象 head: cdc19798840cdee68d21951d6702f6fb780adb55

1. 詰まった箇所: `client/packages/core/package.json`: bun workspace でも `@pelway/contracts` を dependencies に書かないと `bun check` 側で TS2307 になった。`.agents/skills/verify-pelway/verify-run.test.sh` では、この実行環境の `/tmp` の所有者が uid 65534 に見えて安全検査を通らず、`TMPDIR=/dev/shm` で通った。
2. 曖昧だった文: 「`crates/pelway-client-core/tests/*.rs` の試験のそれぞれに、同じ入力と期待値の `*.test.ts` が `client/packages/core/src/` にある」（Issue #752「受け入れ条件」）。
3. 仮定と解釈: `decision.rs` の `#[cfg(test)]` は `tests/*.rs` ではないが、判断待ちの盤の振る舞いを移す対象と解釈した。`decision.test.ts` は分割計画では PR 2 の範囲である。選ばなかった解釈: 統合試験 3 本だけを移し decision は無試験にする。分割した PR 1・2 では `Part of #752`、最後の PR 3 だけで `Closes #752` にする。これは `Closes #<N>` を入れる既定から外れるが、根拠は 2026-12-15 の 3 分割の判断で、範囲は参照形式だけとする。
4. 足りなかった情報・検証手段: ts-rs の生成型に `ApprovalLedger` と `TsMs` が無く、DecisionBoard 内に判断待ちの台帳の必要部分だけを写すかどうかは Rust の ledger と decision の両方を読む必要があった。
5. 改善案: Issue #752 の「背景・前提」に「`decision.rs` の単体試験も移すか」を明記する文を足す。`verify-run.test.sh` の一時ディレクトリが実行環境の uid 対応付けで失敗するときの診断メモを `docs/dev-environment.md` に足す。

使ったスキル: implement-issue, typescript-best-practices, principle-type-system-discipline, .agents/skills/diagnosing-bugs
## 実装者メモ（round 2）

対象 head: 9f3e6f77e5f5f948e8bb13acdd806efd321d426c

1. 詰まった箇所: JavaScript の `replace` は置換文字列の `$&` などを特別に解釈し、Rust の `str::replace` と違った。JavaScript の `trim()` と Rust の `str::trim()` では U+0085・U+FEFF の扱いが逆にずれていた。`approval_in_progress` の中間応答は、最後の応答だけを検査する形だと通知を返しても見逃した。round 2 の approve に残った `[文書のずれ]` nit への再対応では、`## 失敗の筋（round 2 の最終）` を追加しただけで、挙動は変えなかった。
2. 曖昧だった文: 「`crates/pelway-contract/src/approval.rs:148` と同じ White_Space 判定」（Codex の must-fix）— Rust のどの Unicode 版の表かは書かれていなかった。
3. 仮定と解釈: White_Space は Rust の `char`/`str` が使う Unicode White_Space 属性の集合と解釈し、U+0009–U+000D・U+0020・U+0085・U+00A0・U+1680・U+2000–U+200A・U+2028・U+2029・U+202F・U+205F・U+3000 の 25 字を明示した。rustc で全 Unicode スカラー値を調べた一覧と TypeScript の正規表現の一覧に差が無いことを確かめた。`CardId` は `replace` の置換関数へ渡して挿入する。Claude の `[文書のずれ]` nit だった作業ログの PR 2・3 範囲の書き方も、印付き nit を直す決まりに従ってこの round で直した。
4. 足りなかった情報・検証手段: この実行環境では変わらず `/tmp` の所有者が uid 65534 に見えるため、full verify は `TMPDIR=/dev/shm` で実行した。round 2 の red は隔離 worktree ではなく、修正前のブランチに回帰試験を足した時点の `bun test`（3 fail）で確かめた。文書だけの再対応を別名の作業ブランチで検証したとき、1 回目の verify は mbx 管理の target で cargo が fingerprint の親ディレクトリを見つけられず exit 101、2 回目は root node_modules を symlink で借りていたため verify の印がコミットの tree とずれた。root node_modules を frozen lockfile で実ディレクトリに入れ直した 3 回目の full verify は exit 0 だった。
5. 改善案: `crates/pelway-contract` 側の経路ヘルパーの試験にも `$&` などを含む ID を足し、Rust 側でも置換が文字列どおりであることを固定するとよい。TypeScript 側で Unicode White_Space の表を手で写す場所が増えたら、生成済みの契約データへ移すかを検討するとよい。

使ったスキル: implement-issue, typescript-best-practices, principle-type-system-discipline

## 実装者メモ（PR 2 round 1）

対象 head: 664948ade24f5f0c95c2629643ed283944154800

1. 詰まった箇所: PR 2 の最初の push は main 基準の pr-size ゲートに止まったため、恒久の git config は書かず、その push だけ `GIT_CONFIG_PARAMETERS` で `branch.agent/752-decision-board.gh-merge-base=agent/752-approval-card` を渡した。この環境変数ではキーと値全体を単一引用符で囲まないと `bogus format` になった。親 PR #1176 の round 2 を merge で取り込んだあと、判断待ちの作成検査にも同じ空白集合のずれがあることを見つけ、`rust-whitespace.ts` に共通化して直した。
2. 曖昧だった文: 「`crates/pelway-client-core/tests/*.rs` の試験のそれぞれに、同じ入力と期待値の `*.test.ts` が `client/packages/core/src/` にある」（Issue #752「受け入れ条件」）。
3. 仮定と解釈: `decision.rs` の `#[cfg(test)]` は `tests/*.rs` ではないが、判断待ちの盤の振る舞いを移す対象と解釈した。`decision.test.ts` は分割計画では PR 2 の範囲である。選ばなかった解釈: 統合試験 3 本だけを移し decision は無試験にする。
4. 足りなかった情報・検証手段: ts-rs の生成型に判断待ちの台帳全体が無く、DecisionBoard 内に必要部分だけを写すかどうかは Rust の ledger と decision の両方を読む必要があった。
5. 改善案: Issue #752 の「背景・前提」に「`decision.rs` の単体試験も移すか」を明記する文を足す。積み上げ PR の pr-size の測り方を、最初の push の前に確かめる手順へ早く移すとよい。

使ったスキル: implement-issue, typescript-best-practices, principle-type-system-discipline, .agents/skills/diagnosing-bugs

## 実装者メモ（PR 2 round 2）

対象 head: 4923fc6f8ae9e4f9ad4d528595d754d1fedf0f7a

1. 詰まった箇所: TypeScript の `Result` は `ok` を確かめないまま再送結果どうしを比較すると、初回と再送が同じエラーでもテストが通った。作業ログでは、PR 1 の round 1 メモを PR 2 の内容で上書きしていたため、PR 1 の最後の版へ戻して PR 2 の節を分けた。main の取り込みでは `client/README.md` だけが競合し、main 側は PR #891 のワイヤ上の型と PR #1175 の i18n・tokens の行への分解、PR 側は `packages/core` 行への判断待ちの盤の追加だった。両立するため main 側の表を残し、core 行だけを重ねた。
2. 曖昧だった文: 「Rust の各試験と同じ入力・期待値」（Codex の must-fix）。
3. 仮定と解釈: Rust の `assert_eq!(card.version, 2)` と `.unwrap()` は「同じ期待値」に含めると解釈し、読み直したカードの版と各確定の成功を TS の対応試験で確かめた。`client/README.md` の構成表は公開 API に合わせる文書と解釈し、判断待ちの盤を足した。main が core 行を判断待ちの盤なしに残していたのは PR 2 をまだ含まないためで、盤の記述を落とす意図とは解釈しなかった。
4. 足りなかった情報・検証手段: この環境では `/home/hatai/.bun/install/cache` が読み取り専用なので、`BUN_INSTALL_CACHE_DIR` を `.pelway-verify/bun-cache` に向けた。`bun` 1.4.5 の stable 本体は `lint` を持たず、client の package script 経由では再帰して `E2BIG` を出しながら終了コード 0 を返す。lock 外れで残っていた canary binary の `lint --no-script` では 0 errors / 1 warning だった。
5. 改善案: `client/scripts/canary-bun.ts`・`client/package.json`・`client/README.md` の lint 起動を、実際に lint を持つ版と script 再帰にならない形にそろえる。`docs/agents/implement-issue-details.md` に、この環境の bun cache が読み取り専用のときの `BUN_INSTALL_CACHE_DIR` の診断を足す。

使ったスキル: implement-issue, typescript-best-practices, principle-type-system-discipline

## 実装者メモ（PR 3 round 1）

対象 head: f9420bcb1c0cdf1952f5ca9bcbc45e975e3de4b2

1. 詰まった箇所: `client/packages/core/package.json`: bun workspace でも `@pelway/contracts` を dependencies に書かないと `bun check` 側で TS2307 になった。`.agents/skills/verify-pelway/verify-run.test.sh` では、この実行環境の `/tmp` の所有者が uid 65534 に見えて安全検査を通らず、`TMPDIR=/dev/shm` で通った。PR 3 の最初の push は main 基準の pr-size ゲートに止まったため、恒久の git config は書かず、その push だけ `GIT_CONFIG_PARAMETERS` で `branch.agent/752-input-keys.gh-merge-base=agent/752-decision-board` を渡した。この環境変数ではキーと値全体を単一引用符で囲まないと `bogus format` になった。main `63cef389d5e42a57c5d9f6e189a390041956bbea` の取り込みではこの作業ログだけが競合し、main 側の PR 1・PR 2 の節を残し、PR 3 の記録はこの節に分けた。
2. 曖昧だった文: 「`crates/pelway-client-core/tests/*.rs` の試験のそれぞれに、同じ入力と期待値の `*.test.ts` が `client/packages/core/src/` にある」（Issue #752「受け入れ条件」）。
3. 仮定と解釈: Rust の `input.rs` の状態ごとの試験は、同じ入力と期待値を保ったまま TypeScript 側では状態遷移の表にまとめてよいと解釈した。メンション候補一覧が開いている間の Enter・Esc は IME 変換中でも一覧への操作にし、閉じているときの変換中 Enter は送信しない。main 側が PR 1 round 1 メモの復元と PR 2 メモの分離を意図し、PR 側が PR 3 の対象 head と `GIT_CONFIG_PARAMETERS` の記録を意図していたため、どちらかを落とす解消ではなく節を分ける解消にした。
4. 足りなかった情報・検証手段: 積み上げブランチの pr-size は main 基準では親 PR の差分まで数えるため、`scripts/pr-size.sh --base origin/agent/752-decision-board` で測る必要があった。PR #1178 が main に入ったあとの merge commit では、`mise run pr-size`（main 基準）で測った。
5. 改善案: 積み上げ PR の pr-size の測り方を、最初の push の前に確かめる手順へ早く移すとよい。

使ったスキル: implement-issue, write-pull-request

## 実装者メモ（PR 3 round 2）

対象 head: 0d39adf1960ea182f354dab9b11930061e40e7ef

1. 詰まった箇所: `client/packages/core/src/input.test.ts`: 両レビューが指摘した Composing Escape の抜けは、実装 `input.ts` が開いているメンション一覧の操作を除く変換中のキーを既に `Action.None` にしていたため製品コードの修正では起こせず、試験強化だけになった。1 回目の `mise run verify` は `i-slint-compiler` の fingerprint 作成に失敗するこの環境の flake で 27.76s に落ち、再実行で通った。
2. 曖昧だった文: 「(b) 入力のキーの扱いが、変換中（`isComposing`）の Enter・Esc を送信・取り消しにしない → 該当の試験」（Issue #752 の分割計画の PR 3）
3. 仮定と解釈: 「送信・取り消しにしない」は、開いているメンション一覧の Esc（`DismissMentionList`）を例外に、閉じた `MessageInput` で `Send`、承認・決定ボタンで `Approve`・`Decide` にしない意味と読んだ。実装を複製して直す選択は取らず、公開 seam `onKey` の判定表を試験で固定した。
4. 足りなかった情報・検証手段: 実装が既に正しいため通常の red が出せず、変換中の Escape を `Send`・`Approve`・`Decide` に返す一時 mutation と、DecisionButton だけ `Decide` に返す一時 mutation で、追加断言がそれぞれ fail になることを確かめて実装を復元した。
5. 改善案: `docs/agents/implement-issue-details.md` の「テストが red にならないとき」に「レビューで既に正しい実装の抜け穴指摘を受けた round では、一時 mutation で追加試験の検出力を確かめ、結果を実装者メモに書く」を足す。

使ったスキル: implement-issue, write-pull-request, .agents/skills/tdd（seam: 公開関数 `onKey`）

## 実装者メモ（PR 3 round 3・[文書のずれ] の nit のみ）

対象 head: 450bd122e5dc7096cc148f25b52b2b9dc0a40991

1. 詰まった箇所: 手順 9「Approve のとき」: Devin の approve に残った `[文書のずれ]` nit だけを直す round で、製品コードと試験は変えず、PR 3 round 1・round 2 の「使ったスキル」だけを照合できる記録に直した。
2. 曖昧だった文: 「使ったスキル: <この作業で使った skill 名を列挙する。輸入スキルは `.agents/skills/<name>` のパスで書き、`tdd` を使ったときは選んだ seam も併記する。無ければ「なし」>」（`.agents/skills/implement-issue/SKILL.md`「5. 実装者メモ」）
3. 仮定と解釈: `typescript-best-practices`・`principle-type-system-discipline` は repo とユーザーレベルの skill 一覧のどちらにも無く、適用した証跡として残せないと解釈して列挙から外した。round 1 の PR 作成と round 2 の本文更新では `write-pull-request` を使い、round 2 の試験強化では `.agents/skills/tdd` を seam 公開関数 `onKey` で使ったと記録した。
4. 足りなかった情報・検証手段: 過去 round でどの skill を読んだかの機械的な証跡が無く、`.agents/skills`、`skills-lock.json`、`~/.agents/skills` の存在確認とこの round の作業記録で突き合わせた。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「5. 実装者メモ」に「repo 外の skill は repo 外と明記し、存在を確かめられない skill 名は書かない」を足す。

使ったスキル: implement-issue, write-pull-request, ユーザーレベルの receiving-code-review（repo 外。手順の根拠にはしない）
