# Issue #1232 の作業ログ

## 失敗の筋（実装前）
- 失敗の筋: `.env.schema` が無い、または 3 tier と agent-gh が読む認証項目の宣言が足りず、宣言と実装の突き合わせができない。 確かめ方: `bash scripts/tests/env-check.test.sh` の `schema` ケース。`.env.schema` の item と tier 記述をテスト側で読み、`scripts/agent-gh` の認証項目名と突き合わせる。
- 失敗の筋: preflight が不足項目を名前以外の値つきで出す、不足があっても終了コード 0 で返る、または tier・role の指定を受け付けない。 確かめ方: `bash scripts/tests/env-check.test.sh` の `sandbox_missing`、`sandbox_present`、`bad_args` ケース。
- 失敗の筋: fnox 設定や age 鍵の無い環境で、Daytona の停止原因だった `PELWAY_DEV_APP_ID` の不足を作業前に検出できない。 確かめ方: `bash scripts/tests/env-check.test.sh` の `fleet_missing` ケース。空の HOME で `scripts/env-check fleet dev` を実行する。
- 失敗の筋: fnox 設定に秘密の名前があっても、age 鍵や秘密の項目の欠落を見逃し、preflight が通る。 確かめ方: `bash scripts/tests/env-check.test.sh` の `fleet_incomplete` と `fleet_present` ケース。
- 失敗の筋: 人間の共同開発者向けに gh ログインの有無を確かめられない。 確かめ方: `bash scripts/tests/env-check.test.sh` の `collaborator_missing` と `collaborator_present` ケース。
- 失敗の筋: `docs/dev-environment.md` に tier ごとのセットアップと preflight の使い方が無く、利用者が発見できない（実装前に grep で確認済み）。 確かめ方: 実装後に `docs/dev-environment.md` の該当節を引用し、3 tier と `mise run env-check -- <tier> [role]` の説明があることを PR 本文で確認する。

## 実装者メモ（round 1）
対象 head: e5ab01ab88ef795a14e88fddd7a16762217fc391
1. 詰まった箇所: 手順 4: sandbox の宣言は、現行の `scripts/agent-gh` が読む名前だけでは Issue 本文の直接注入を表せず、並行する Issue #1231 の成果物が未マージだった。
2. 曖昧だった文: 「宣言と実装（agent-gh が実際に読む項目）の対応が取れていることを、項目名の突き合わせで確認できる」（Issue #1232 本文「受け入れ条件」）
3. 仮定と解釈: fleet は現行の `agent-gh` が読む fnox 項目名、sandbox は Issue 本文の直接注入に対応する `PELWAY_<ROLE>_INSTALLATION_TOKEN` を宣言する。issue の補足どおり、#1231 未マージの前提で進め、そのずれを PR 本文に明記する。
4. 足りなかった情報・検証手段: Varlock の実行ツールは mise に無いため、env-spec としての完全な検証ではなく、`.env.schema` を読む自作 checker と shell テストで確かめた。実装コミットの push では `scripts/env-check` の新規 executable mode（100755）を `createCommitOnBranch` で再現できず、`agent-gh-resign` が「この push は署名なしのままにします」と報告した（push 自体は終了コード 0）。
5. 改善案: Issue #1231 側のマージ後に `docs/dev-environment.md` の「環境契約と preflight（env-check）」で sandbox の注記を現行動作に合わせる。
使ったスキル: implement-issue、`.agents/skills/tdd`（seam: `scripts/env-check` の CLI 境界と `.env.schema` の宣言）

## 失敗の筋（最終）
- 失敗の筋: `.env.schema` が無い、または 3 tier と agent-gh が読む認証項目の宣言が足りず、宣言と実装の突き合わせができない。 確かめ方: `bash scripts/tests/env-check.test.sh` の `schema` ケース。`.env.schema` の item と tier 記述をテスト側で読み、`scripts/agent-gh` の認証項目名と突き合わせる。
- 失敗の筋: preflight が不足項目を名前以外の値つきで出す、不足があっても終了コード 0 で返る、または tier・role の指定を受け付けない。 確かめ方: `bash scripts/tests/env-check.test.sh` の `sandbox_missing`、`sandbox_present`、`bad_args` ケース。
- 失敗の筋: fnox 設定や age 鍵の無い環境で、Daytona の停止原因だった `PELWAY_DEV_APP_ID` の不足を作業前に検出できない。 確かめ方: `bash scripts/tests/env-check.test.sh` の `fleet_missing` ケース。空の HOME で `scripts/env-check fleet dev` を実行する。
- 失敗の筋: fnox 設定に秘密の名前があっても、age 鍵や秘密の項目の欠落を見逃し、preflight が通る。 確かめ方: `bash scripts/tests/env-check.test.sh` の `fleet_incomplete`、`fleet_present`、`review_present`、`qa_present` ケース。
- 失敗の筋: 人間の共同開発者向けに gh ログインの有無を確かめられない。 確かめ方: `bash scripts/tests/env-check.test.sh` の `collaborator_missing` と `collaborator_present` ケース。
- 失敗の筋: `docs/dev-environment.md` に tier ごとのセットアップと preflight の使い方が無く、利用者が発見できない。 確かめ方: `docs/dev-environment.md` の「環境契約と preflight（env-check）」を読み、3 tier の表と `mise run env-check -- <tier> [role]` の実行例があることを確認する。

## 失敗の筋（round 2 の最終）

- 失敗の筋: schema 検査が tier・role・項目名の組を見ず、role の付け違いや検査用 Python の異常終了を見逃す。確かめ方: `scripts/tests/env-check.test.sh` の `schema` ケース。
- 失敗の筋: preflight が値を出す、不足を成功扱いする、または sandbox の review / qa だけ項目名を誤る。確かめ方: `sandbox_<role>_missing`、`sandbox_<role>_present`、`bad_args`。
- 失敗の筋: fnox 設定や age 鍵の無い環境で `PELWAY_DEV_APP_ID` の不足を作業前に検出できない。確かめ方: `fleet_missing`。
- 失敗の筋: 無関係な provider の鍵で role の鍵不足を代替できる、無関係な provider の鍵不足で落ちる、または UTF-8 として読めない設定で traceback を出す。確かめ方: `fleet_unrelated_key_cannot_substitute`、`fleet_unrelated_key_not_required`、`fleet_unicode_config`。
- 失敗の筋: `key_file` の無い review / qa provider で role 用パスを使い、fnox 既定の鍵の有無を誤判定する。確かめ方: `review_default_key_not_role_path`、`review_default_key_present`、`review_default_key_xdg`。
- 失敗の筋: GitHub Enterprise だけの gh ログインを github.com のログインと誤認する。確かめ方: `collaborator_missing` と `collaborator_present`。
- 失敗の筋: `docs/dev-environment.md` に tier ごとのセットアップと preflight の使い方が無く、利用者が発見できない。確かめ方: 「環境契約と preflight（env-check）」の表と実行例を確認する。

## 実装者メモ（round 2）
対象 head: 1b53af77d13db18a327b938a5912d92d9d6a3814
1. 詰まった箇所: `scripts/env-check`: age 鍵の検査を role の秘密が使う provider に絞る必要があり、あわせて行数上限内でテストを増やすため fixture 生成を共通化した。実装コミットの push では手順どおり `origin HEAD` を付けず、自動再署名が base SHA を受け取れなかった。
2. 曖昧だった文: 「宣言と実装（agent-gh が実際に読む項目）の対応が取れていることを、項目名の突き合わせで確認できる」（Issue #1232 本文「受け入れ条件」）
3. 仮定と解釈: sandbox のトークン名はスレッドの補足どおり #1231 未マージの仮の契約なので、その指摘は修正せず反論する。fnox provider は `provider-names` を正本としつつ、秘密項目が指定する provider も必要な鍵の対象に含める。
4. 足りなかった情報・検証手段: fnox の provider 名と `key_file` の実例は `scripts/setup/agent-accounts.sh` とこのマシンの設定の構造で確かめ、`key_file` 未指定時の既定は一時 HOME に置いた fnox の `get` で確かめた。UTF-16 の設定は復号せず TOML として読めないことだけを shell テストで確かめた。このマシンでは `/tmp` の所有者が root ではないため、無関係な `verify-run.test.sh` が失敗し、full verify は `TMPDIR=/dev/shm/pelway-verify-tmp` で再実行した。
5. 改善案: Issue #1231 側のマージ後に `.env.schema` の sandbox 項目名と `docs/dev-environment.md` の仮の契約の注記を、実装された provider の入力名へ揃える。
使ったスキル: implement-issue、`.agents/skills/tdd`（seam: `scripts/env-check` の CLI 境界と `.env.schema` の宣言）。

## 失敗の筋（round 3 の最終）

- 失敗の筋: schema 検査が agent-gh の完全な `PELWAY_*` 名を拾えず、抽出 0 件や role ごとの `path-env` の付け違いを見逃す。確かめ方: `scripts/tests/env-check.test.sh` の `schema` ケース。
- 失敗の筋: sandbox が注入トークンを要求し、fnox 設定が無いまま preflight を通す。確かめ方: `sandbox_<role>_missing` と `sandbox_<role>_present`。
- 失敗の筋: preflight が Python 3.11 以上を要求し、外部 sandbox で検査を始められない。確かめ方: `schema` ケースの implementation 検査と、bash で動く各ケース。
- 失敗の筋: 使われない provider の鍵不足で fleet が失敗する、または対象 provider の鍵不足を見逃す。確かめ方: `fleet_custom_provider_present` と `fleet_custom_provider_missing`。
- 失敗の筋: fnox の名前の存在を深読みして設定ファイルが読めるだけの環境を落とす、または鍵不足を見逃す。確かめ方: `fleet_incomplete`。
- 失敗の筋: UTF-8 として読めない設定で traceback を出す、親の `XDG_CONFIG_HOME` で結果が変わる、または QA の既定パスの外の設定を見ない。確かめ方: `fleet_unicode_config`、`review_default_key_xdg`、`qa_present`。

## 実装者メモ（round 3）
対象 head: bee79f32b1fb30df2c99d6a9b5238fd7386597bd
1. 詰まった箇所: `scripts/env-check`: bash で浅く読む要件と、age 鍵だけは provider 参照に応じて判定する要件を両立させる必要があった。追加行 800 行の上限に近く、schema の不要な `age-key-item` メタデータを外して行数を戻した。
2. 曖昧だった文: 「「あるかどうか」の判定は、環境変数なら非空、fnox の名前なら設定ファイルが読めること、までにとどめる。preflight で `fnox get` を呼ばない。」（Issue #1232 本文「受け入れ条件への追記」）
3. 仮定と解釈: fnox の名前は設定ファイルが UTF-8 として読めればよく、個別の秘密項目や age 鍵には連動しないと解釈した。fleet の age 鍵は元の受け入れ条件に残るので、対象の秘密が実際に参照する provider だけを読み、未指定時は `default_provider`、それも無ければ schema の既定名を使う。Python の TOML 解析と注入トークン契約は選ばなかった。
4. 足りなかった情報・検証手段: fnox が書く設定形式の全構文は分からないため、setup が作る `[providers.<名前>]`・`[secrets]`・`[secrets.<名前>]` の単純な代入に限定し、その制限を docs に明記した。round 2 のレビュー本文は GitHub の review `6389369573`・`6389509336` と委託記録 `run=7802849906`・`run=7802850770` を突き合わせて読み、bash 実装は `bash scripts/tests/env-check.test.sh` で確かめた。
5. 改善案: `docs/dev-environment.md` の「環境契約と preflight（env-check）」に、`scripts/setup/agent-accounts.sh` の生成形式を変えるときは env-check の fixture も同時に更新する確認を足す。
使ったスキル: implement-issue、`.agents/skills/tdd`（seam: `scripts/env-check` の CLI 境界と `.env.schema` の宣言）

## 失敗の筋の見直し（round 4）
#1231 のマージで sandbox の筋を fnox 設定から env プロバイダの注入元へ置き換え、token file の metadata と `~` の扱いを足した。fleet の provider・UTF-8・docs の筋は残す。

## 失敗の筋（round 4 の最終）

- 失敗の筋: schema 検査が agent-gh の完全な `PELWAY_*` 名を拾えず、抽出 0 件や role ごとの `path-env` の付け違いを見逃す。確かめ方: `schema` ケース。
- 失敗の筋: sandbox を fnox 設定の契約へ戻す、env プロバイダの明示を見ない、または token と token file の両方・どちらも無しを見逃す。確かめ方: `sandbox_<role>_missing`、`sandbox_<role>_present`、`sandbox_fnox_not_substitute`、`sandbox_token_both`、`sandbox_provider_wrong`。
- 失敗の筋: token file の metadata を agent-gh とずらし、symlink・mode 0600 以外・空・4096 バイト超・`~` のパスを通す。確かめ方: `sandbox_token_file_symlink`、`sandbox_token_file_mode`、`sandbox_token_file_empty`、`sandbox_token_file_limit`、`sandbox_token_file_oversize`、`sandbox_token_file_tilde`。
- 失敗の筋: 直接注入の token の空白を見逃す、または値を出力へ出す。確かめ方: `sandbox_token_whitespace` と secret leak の grep。
- 失敗の筋: fleet で対象の秘密が参照しない provider の鍵を要求する、参照する provider の鍵不足を見逃す、UTF-8 でない設定で traceback を出す、または環境変数の `~` を実装と違う意味に展開する。確かめ方: `fleet_custom_provider_present`、`fleet_default_provider_present`、`fleet_custom_provider_missing`、`fleet_unicode_config`、`fleet_config_tilde`。
- 失敗の筋: `docs/dev-environment.md` に tier ごとのセットアップと preflight の使い方が無く、利用者が発見できない。確かめ方: 「環境契約と preflight（env-check）」の表と実行例を確認する。

## 実装者メモ（round 4）
対象 head: ca645ecc4c377e4e9e7a6fe0b7fb99137c9c07a4
1. 詰まった箇所: 手順 6: 初回の `TMPDIR=/dev/shm/pelway-verify-tmp` は共有 dir が欠けていて mise の一時 dir 作成に失敗したため、専用 dir に変えて通した。schema は追加 800 行上限に合わせ、metadata を 1 行の no-space `key:value` へ集約し、重複する fixture 実行を helper へ寄せた。
2. 曖昧だった文: 「sandbox tier の要件は「fnox 設定ファイルが置いてあること」と宣言する（トークン直接注入の経路は [Issue #1231](https://github.com/hatai/Pelway/issues/1231) の範囲）。」（Issue #1232「受け入れ条件への追記」）。#1231 マージ後の env プロバイダを優先する 2026-12-18 の継続指示で、この古い fnox 条件は sandbox へ適用しないと解釈した。
3. 仮定と解釈: sandbox の provider は `env` 固定、token file の内容と適合 role の検査は `agent-gh` に残し、preflight は metadata のみを見る。`~` は agent-gh と同じく展開しない。Approve 前の Ready 化は通常手順と違うが、今回の hatai 承認済み継続指示の範囲で行う。
4. 足りなかった情報・検証手段: 実トークンの配布経路は無いため、file・直接注入の成功は権限付き fixture のみ。実装 push は `ca645ecc4c377e4e9e7a6fe0b7fb99137c9c07a4` へ成功したが、merge commit を含むため `agent-gh-resign: 今回 push した範囲に署名済みと署名なしのコミットが混在しているため、この push は署名なしのままにします` で署名なしのまま残った（technical limitation）。
5. 改善案: `docs/dev-environment.md` の「環境契約と preflight（env-check）」に、kind ごとの判定を表で示す。
使ったスキル: implement-issue、`.agents/skills/tdd`（seam: `scripts/env-check` の CLI 境界と `.env.schema` の宣言）

## 失敗の筋（round 6 の最終）
- round 4 の最終の筋は残す。追加の失敗の筋: `PELWAY_AGENT_TOKEN` と `PELWAY_AGENT_TOKEN_FILE` が export されたままだと、preflight が起動する補助コマンドへ注入元が漏れる。確かめ方: `sandbox_token_both` の fake `dirname` が子環境に両変数が無いことを確かめる。
- round 6 の追加: 漏洩検査が最初の `dirname` だけを見ると、schema 用 awk や token file 検査の stat への再継承を見逃す。確かめ方: 両指定の拒否系で dirname・awk、file-only 成功系で dirname・awk・stat の各 probe の起動と非漏洩を確かめる。fnox 設定をファイル引数で渡すと、代入形式（`x=y`）やオプション形式（`-o`）の相対ファイル名で awk・iconv が意図しない動作をする。確かめ方: qa の成功系を `x=y` と `-o` の名の設定で通す。

## 実装者メモ（round 5）
対象 head: be419de43d2b79655e8ad2195b4b982e8f7ee9d2
1. 詰まった箇所: 手順 4: 両変数を同時に export すると契約上は不足になるため、成功系ではなく `sandbox_token_both` の実行に fake `dirname` を載せ、最初の外部コマンドの環境で漏れを再現した。追加 800 行上限に合わせ、worklog の空行だけを詰めた。
2. 曖昧だった文: 「preflight も最初の外部コマンドより前に両変数の export 属性を外し、子プロセスに注入元が渡らないことを試験で確かめてください。」（codex review 6405663781）。`export -n` は値を shell 変数に残すため、これに合うと解釈した。
3. 仮定と解釈: 対象は codex が挙げた 2 変数だけに限定し、`PELWAY_AGENT_TOKEN_PROVIDER` は秘密値ではないため今回の scrub 対象に足さない。最初の外部コマンドで落ちれば、その後の awk・stat など同じ環境継承の子プロセスにも同じ属性で届くとみなした。
4. 足りなかった情報・検証手段: すべての補助コマンドを個別には置き換えていない。fake `dirname` が両変数を見ないこと、既存の成功系で preflight 自身は値を使えることを確かめた。docs の nit 2 件と scope docs のコメントは行数を増やさず更新した。
5. 改善案: `scripts/tests/env-check.test.sh` の fake 補助コマンドを用途ごとに作らず、子環境を記録する共通 helper にする。
使ったスキル: implement-issue、`.agents/skills/tdd`（seam: `scripts/env-check` の CLI 境界と子プロセス環境）

## 実装者メモ（round 6）
対象 head: dd7437e44a21721185ed80d360f5d4646d26e30e
1. 詰まった箇所: 手順 4: gawk は `-o` や `-x` の名のファイルを普通に読んでしまうため、awk の回帰検出は代入形式 `x=y`、iconv の検出は引数欠落でエラー終了する `-o` に分けた。追加 800 行上限に合わせ、`.env.schema` の項目間の空行（パーサは項目行でリセットするため不要）を詰めた。
2. 曖昧だった文: 「設定ファイルはシェルで読み取り専用に開き、両コマンドに標準入力で渡すこと。」（codex review 6407437589）。`<"$path"` のリダイレクトで読み取り専用に開き、iconv・awk の双方へファイル引数を渡さない形に合うと解釈した。
3. 仮定と解釈: schema 用 awk が読む `.env.schema` はリポジトリ内の固定パスで呼び出し元が名前を制御できないため対象外とし、fnox 設定ファイルを渡す 2 箇所だけを直した。probe の起動確認は、両指定の拒否系で dirname・awk、stat が走る file-only 成功系で dirname・awk・stat を確かめる。
4. 足りなかった情報・検証手段: オプション形式のファイル名で iconv がファイルを書き換える経路は手元の glibc iconv で確かめたが、テストはエラー終了と代入形式による scan 空白で検出するに留め、書き換えの再現自体は入れていない。
5. 改善案: 外部コマンドへパスをファイル引数で渡す箇所を検出する lint、または標準入力経由を強制する helper があると再発を防げる。
使ったスキル: implement-issue、`.agents/skills/tdd`（seam: `scripts/env-check` の CLI 境界と子プロセス環境）
