# Issue #1232 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `.env.schema` が無い、または 3 tier と agent-gh が読む認証項目の宣言が足りず、宣言と実装の突き合わせができない。
  確かめ方: `bash scripts/tests/env-check.test.sh` の `schema` ケース。`.env.schema` の item と tier 記述をテスト側で読み、`scripts/agent-gh` の認証項目名と突き合わせる。
- 失敗の筋: preflight が不足項目を名前以外の値つきで出す、不足があっても終了コード 0 で返る、または tier・role の指定を受け付けない。
  確かめ方: `bash scripts/tests/env-check.test.sh` の `sandbox_missing`、`sandbox_present`、`bad_args` ケース。
- 失敗の筋: fnox 設定や age 鍵の無い環境で、Daytona の停止原因だった `PELWAY_DEV_APP_ID` の不足を作業前に検出できない。
  確かめ方: `bash scripts/tests/env-check.test.sh` の `fleet_missing` ケース。空の HOME で `scripts/env-check fleet dev` を実行する。
- 失敗の筋: fnox 設定に秘密の名前があっても、age 鍵や秘密の項目の欠落を見逃し、preflight が通る。
  確かめ方: `bash scripts/tests/env-check.test.sh` の `fleet_incomplete` と `fleet_present` ケース。
- 失敗の筋: 人間の共同開発者向けに gh ログインの有無を確かめられない。
  確かめ方: `bash scripts/tests/env-check.test.sh` の `collaborator_missing` と `collaborator_present` ケース。
- 失敗の筋: `docs/dev-environment.md` に tier ごとのセットアップと preflight の使い方が無く、利用者が発見できない（実装前に grep で確認済み）。
  確かめ方: 実装後に `docs/dev-environment.md` の該当節を引用し、3 tier と `mise run env-check -- <tier> [role]` の説明があることを PR 本文で確認する。

## 実装者メモ（round 1）

対象 head: e5ab01ab88ef795a14e88fddd7a16762217fc391

1. 詰まった箇所: 手順 4: sandbox の宣言は、現行の `scripts/agent-gh` が読む名前だけでは Issue 本文の直接注入を表せず、並行する Issue #1231 の成果物が未マージだった。
2. 曖昧だった文: 「宣言と実装（agent-gh が実際に読む項目）の対応が取れていることを、項目名の突き合わせで確認できる」（Issue #1232 本文「受け入れ条件」）
3. 仮定と解釈: fleet は現行の `agent-gh` が読む fnox 項目名、sandbox は Issue 本文の直接注入に対応する `PELWAY_<ROLE>_INSTALLATION_TOKEN` を宣言する。issue の補足どおり、#1231 未マージの前提で進め、そのずれを PR 本文に明記する。
4. 足りなかった情報・検証手段: Varlock の実行ツールは mise に無いため、env-spec としての完全な検証ではなく、`.env.schema` を読む自作 checker と shell テストで確かめた。実装コミットの push では `scripts/env-check` の新規 executable mode（100755）を `createCommitOnBranch` で再現できず、`agent-gh-resign` が「この push は署名なしのままにします」と報告した（push 自体は終了コード 0）。
5. 改善案: Issue #1231 側のマージ後に `docs/dev-environment.md` の「環境契約と preflight（env-check）」で sandbox の注記を現行動作に合わせる。

使ったスキル: implement-issue、`.agents/skills/tdd`（seam: `scripts/env-check` の CLI 境界と `.env.schema` の宣言）

## 失敗の筋（最終）

- 失敗の筋: `.env.schema` が無い、または 3 tier と agent-gh が読む認証項目の宣言が足りず、宣言と実装の突き合わせができない。
  確かめ方: `bash scripts/tests/env-check.test.sh` の `schema` ケース。`.env.schema` の item と tier 記述をテスト側で読み、`scripts/agent-gh` の認証項目名と突き合わせる。
- 失敗の筋: preflight が不足項目を名前以外の値つきで出す、不足があっても終了コード 0 で返る、または tier・role の指定を受け付けない。
  確かめ方: `bash scripts/tests/env-check.test.sh` の `sandbox_missing`、`sandbox_present`、`bad_args` ケース。
- 失敗の筋: fnox 設定や age 鍵の無い環境で、Daytona の停止原因だった `PELWAY_DEV_APP_ID` の不足を作業前に検出できない。
  確かめ方: `bash scripts/tests/env-check.test.sh` の `fleet_missing` ケース。空の HOME で `scripts/env-check fleet dev` を実行する。
- 失敗の筋: fnox 設定に秘密の名前があっても、age 鍵や秘密の項目の欠落を見逃し、preflight が通る。
  確かめ方: `bash scripts/tests/env-check.test.sh` の `fleet_incomplete`、`fleet_present`、`review_present`、`qa_present` ケース。
- 失敗の筋: 人間の共同開発者向けに gh ログインの有無を確かめられない。
  確かめ方: `bash scripts/tests/env-check.test.sh` の `collaborator_missing` と `collaborator_present` ケース。
- 失敗の筋: `docs/dev-environment.md` に tier ごとのセットアップと preflight の使い方が無く、利用者が発見できない。
  確かめ方: `docs/dev-environment.md` の「環境契約と preflight（env-check）」を読み、3 tier の表と `mise run env-check -- <tier> [role]` の実行例があることを確認する。
