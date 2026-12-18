# Issue #1231 の作業ログ

分割前の経緯（round 1〜5。閉じた PR #1241 で進めた合体型の記録）は PR #1241 とその作業ログを参照。このファイルは分割後（round 6 以降）の記録を置く。round 6 は PR A（PR #1259、env 注入基盤）、round 7 は PR B（PR #1260、トークンファイル注入。PR B のブランチにある）に対応する。

## 実装者メモ（round 6）

対象 head: 35fd25be0295bf140367847483867b144f9573e0（再署名前の手元のコミットの sha。push の後に agent-gh-resign が署名付きに付け替えるためリモートの sha は変わるが、tree は同じ）

1. 詰まった箇所: なし
2. 曖昧だった文: なし
3. 仮定と解釈: 分割の作業ではコードの動作を変えず、トークンファイルの注入とその試験を外す。`PELWAY_AGENT_TOKEN_FILE` を受け取ったときは、無視して進めると注入の形を間違えたことに気づけないため終了コード 3 で拒否する形にし、その拒否を確かめる `env_file_injection_unsupported` を足した（ファイルの注入が入る PR B で置き換わる）。作業ログは分割の注意を先頭に足し、round 1〜5 の記録は合わせたブランチの歴史として残す
4. 足りなかった情報・検証手段: 外部発行の短命 installation token は無いまま（実測は hatai がマージ前に行う決定）
5. 改善案: なし

使ったスキル: `.agents/skills/implement-issue`、`ja-text-communication`

## round 6（分割）

- 対象 head: 35fd25be0295bf140367847483867b144f9573e0（再署名前の手元のコミット）
- 経緯: round 5 の push が pr-size ゲート（+841/-47、上限 800）で止まり、hatai は例外を認めず 2026-12-16 の決定どおり分割を指示（Issue #1231 comment 7791693350）。実装担当の分割案（comment 7791837610）をもとに hatai が split-plan を記録（comment 7792011383）。PR #1241 は閉じ、PR A（env 注入基盤、base は main）と PR B（トークンファイル注入、PR A に積む）の 2 本で出し直す
- やったこと: 分割前のブランチ（d2e159a）の merge-base からの差分を現在の main に適用し、トークンファイルの注入（fd 検査付きの読み取り・python3 -I のブロック）とその試験・fixture を外した。`PELWAY_AGENT_TOKEN_FILE` の指定は終了コード 3 で拒否し、`env_file_injection_unsupported` で固定した。dev-environment.md のプロバイダの節は環境変数注入の記述にし、主形式（トークンファイル）は後続の PR で入ることを明記した。QA の呼び出し例と agent-team.md の注入元の記述も環境変数に合わせた
- 未対応・判断待ち: xtrace・allexport の秘密露出は Issue #1252 で扱う。fnox なし実測は hatai がマージ前に行う（実測まで当該条件は未達）
- 検証: `bash scripts/tests/agent-gh.test.sh` は `ok`。`TMPDIR=/dev/shm/p1231-verify-pra2 BUN_INSTALL_CACHE_DIR=/dev/shm/p1231-buncache-a mise run verify` は exit 0（`script-test: 105 tests ok`、530.40 秒）。BUN_INSTALL_CACHE_DIR を向け直したのは、ホストの /home が ext4 のエラーで read-only に remount され bun のキャッシュ（~/.bun/install/cache）に書けなくなっていたためで、検査の内容は変えていない

## 実装者メモ（round 7）

対象 head: c771ab38e（再署名前の手元のコミットの sha。push の後に agent-gh-resign が署名付きに付け替えるためリモートの sha は変わるが、tree は同じ）

1. 詰まった箇所: なし
2. 曖昧だった文: なし
3. 仮定と解釈: 積み上げブランチの最初の push は main 基準の pr-size ゲートで止まる。共通の .git/config は読み取り専用で恒久設定にできないため、issue-752・issue-1027・issue-1030 の前例どおり恒久の git config は書かず、push するコマンドにだけ GIT_CONFIG_PARAMETERS で branch.agent/1231b-env-token-file.gh-merge-base=agent/1231a-env-token-provider を渡した（pre-push のフックは外さず、ゲートは正しい base で +151/-22 を測って通した）。PR B は PR A に積む形で、トークンファイルの注入（fd 検査付きの読み取り・mode・種類・symlink・上限の拒否）とその試験・fixture を分割前のブランチ（d2e159a）から戻す。コードの動作は分割前と同じで、PR A で足した `env_file_injection_unsupported` はファイルの注入に置き換わるため外れる
4. 足りなかった情報・検証手段: 外部発行の短命 installation token は無いまま（実測は hatai がマージ前に行う決定）
5. 改善案: なし

使ったスキル: `.agents/skills/implement-issue`、`ja-text-communication`

## round 7（トークンファイル注入）

- 対象 head: c771ab38e（再署名前の手元のコミット）
- 経緯: hatai の split-plan（Issue #1231 comment 7792011383）に従い、PR A（env 注入基盤）に積む PR B としてトークンファイルの注入を戻す。「注入トークンの主形式はトークンファイル（mode 0600）」の受け入れ条件はこの PR に帰属する
- やったこと: 分割前のブランチの `scripts/agent-gh`・`scripts/tests/agent-gh.test.sh` のトークンファイル注入（`O_NONBLOCK`・`O_NOFOLLOW` で一度だけ開いた fd の fstat と読み取り、`python3 -I`、4096 バイト上限）とその試験（`env_dev_token_file`・`env_insecure_token_file`・`env_nonregular_token_file`・`env_writerless_fifo_token_file`・`env_symlink_token_file`・`env_oversized_token_file`・`env_ambiguous_token_source`）・fixture を戻した。dev-environment.md のプロバイダの節と QA の呼び出し例、agent-team.md の注入元の記述をファイル主形式に戻し、PR A の「主形式は後続の PR で入る」の扱いを解消した
- 未対応・判断待ち: xtrace・allexport の秘密露出は Issue #1252 で扱う。fnox なし実測は hataiがマージ前に行う（実測まで当該条件は未達）。レビューの委託は PR A のマージ後に base を main にしてから行う

## 失敗の筋（round 6 の最終）

分割 PR A（PR #1259）での最終版。トークンファイルの試験を挙げる筋は PR B（PR #1260）にある。

- 失敗の筋: `env` を選んでも fnox の App 秘密鍵を読み、fnox 設定の無い環境で dev の gh / git fetch が動かない
  確かめ方: `scripts/tests/agent-gh.test.sh` の `env_dev_pr_view` と `env_dev_git_fetch`。fnox 由来の fake secret を空にして成功し、`.fnox-args` が残らないこと
- 失敗の筋: 別ロール・期限切れ・検証不能の注入トークンで対象の gh / git を呼んでしまう
  確かめ方: 同テストの `env_role_mismatch`・`env_validation_failed`・`env_review_validation_failed`・`env_qa_validation_failed`。終了コード 3 で対象ログが無く、検証ログだけがあること
- 失敗の筋: REST `GET /user` を検証に使うと、有効な installation token でも 403 になり env provider が常に使えない
  確かめ方: 実トークンでの `scripts/agent-gh dev api user`（HTTP 403）と `scripts/agent-gh dev api graphql -f 'query=query { viewer { login } }' --jq .data.viewer.login`（`pelway-dev[bot]`）。実装は GraphQL viewer を使い、同テストの成功系で検証呼び出し形を固定する
- 失敗の筋: env provider の分岐が dev / qa の許可リストや push の verify / pr-size ゲートを迂回する
  確かめ方: `env_dev_rejects_git_ref_create`・`env_dev_rejects_graphql_mutation`・`env_qa_rejects_api_jq_env`・`env_shell_env_gate_block`・`env_gate_over`
- 失敗の筋: 注入トークンや注入元変数が標準出力・標準エラー・対象子プロセスの環境に残る。review では `--jq` から読める環境に出る
  確かめ方: `env_dev_pr_view`・`env_validation_failed`・`env_review_pr_view`。出力と validation の記録にトークンの値が無いこと。dev / qa では対象の gh には `GH_TOKEN` で渡し（試験はその値を確認する）、注入元変数と内部変数が対象 gh の環境に無いことを確かめる。review ではトークンは `hosts.yml` にだけあり、対象 gh の環境に出ないことを確かめる
- 失敗の筋: ロール検証や対象の gh の起動が短命 token を外部コマンド `env` の argv に載せ、同居プロセスや監査ログに値が出る
  確かめ方: PATH 先頭の fake `env` が argv を記録し、`env_dev_pr_view`・`env_qa_issue_view`・`env_review_pr_view` で注入 token が argv に無いことを検査する
- 失敗の筋: 呼び出し元が export した名前と同じ変数に秘密を入れると、Bash の local が export 属性を受け継ぎ、伏せ字前の診断や値が sed・rm などの子プロセスの環境に出る
  確かめ方: `env_validation_export_attrs`。秘密を保持する変数名を呼び出し元で export して検証を失敗させ、rm と sed の環境にトークンの値が内部変数の行に出ないことを確かめる
- 失敗の筋: 検証用の一時ファイルや review の hosts.yml を作れないとき、set -e の終了コード 1 で止まり、検証不能を終了コード 3 とする取り決めと食い違う
  確かめ方: `env_validation_mktemp_failed`・`env_review_hosts_unwritable`（どちらも終了コード 3 で、検証も対象コマンドも呼ばない）
- 失敗の筋: viewer 検証の stdout と stderr を混ぜ、成功時の debug / warning を名義として読んで正しい token を拒否する
  確かめ方: `env_validation_success_stderr` が成功時 stderr 付きで対象コマンドまで進むことを固定する
- 失敗の筋: `PELWAY_AGENT_TOKEN_FILE` の指定を無視して環境変数だけで進め、注入の形を間違えたことに気づけない
  確かめ方: `env_file_injection_unsupported`。対象と検証のどちらも呼ばず終了コード 3
- 失敗の筋: env provider の作者メールを注入値だけで信頼し、検証した App と無関係の名義で commit / push する
  確かめ方: `env_dev_git_commit_derived_email`・`env_mismatched_git_email`・`env_dev_git_commit`
- 失敗の筋: dev git の作者メールを全コマンドで要求して fetch まで止める、または commit / push で未設定のまま進む
  確かめ方: `env_dev_git_fetch`（メール無しで成功）・`env_mismatched_git_email`（不一致で終了コード 3）・`env_dev_git_commit`（導出メールが使われる）
- 失敗の筋: provider 分岐で従来の fnox 経路が壊れる
  確かめ方: 既存の `dev_mints_token`・`missing_token_fails_closed`・`missing_email_fails_closed` と review / qa の既存テスト。全体は `bash scripts/tests/agent-gh.test.sh` が `ok`

## 失敗の筋（round 8 の最終）

PR #1259 round 2 の修正を反映した最終版。round 6 の最終版に次を足す。

- 失敗の筋: 未知の provider 指定で fnox に黙って切り替わり、env 注入のつもりが秘密鍵経路で動く
  確かめ方: `env_unknown_provider`（`PELWAY_AGENT_TOKEN_PROVIDER=Env` で終了コード 3、fnox・検証・対象 gh のいずれも呼ばない）

## 失敗の筋（round 9 の最終）

PR #1259 round 3 の修正を反映した最終版。round 8 の最終版から確かめ方を次のように更新する。

- 「env provider の作者メールを注入値だけで信頼し、検証した App と無関係の名義で commit / push する」の確かめ方に `env_validation_bad_database_id` を足す（GraphQL が終了コード 0 で正しい login を返しても databaseId が数値でなければ終了コード 3 で対象コマンドを呼ばない。scripts/agent-gh の数値検査を外す変異でこの試験が落ちることを確かめた）
- 「注入トークンや注入元変数が標準出力・標準エラー・対象子プロセスの環境に残る」の確かめ方は、dev / qa では対象の gh に `GH_TOKEN` で渡す実装とずれていたため、round 6 の最終版の記述を実装に合わせて直した（値が無いと確かめるのは出力と validation の記録と、対象 gh の環境の注入元変数・内部変数。トークンそのものを対象 gh の環境から除くのは review）

## 実装者メモ（round 8）

対象 head: 20a78ef8f68ed37864f30c33c5ae17f90d9638fc（再署名前の手元のコミットの sha。push の後に agent-gh-resign が署名付きに付け替えるためリモートの sha は変わるが、tree は同じ）

1. 詰まった箇所: なし
2. 曖昧だった文: なし
3. 仮定と解釈: PR #1259 の round 2（Claude round 1 の修正依頼）に相当する。issue の round 系列では round 8 とする。scripts/agent-gh:37 の「両立」の記述は PR B で両立の判定が入るときに戻す
4. 足りなかった情報・検証手段: なし
5. 改善案: なし

使ったスキル: `.agents/skills/implement-issue`、`ja-text-communication`

## round 8（PR #1259 round 2）

- 対象 head: 20a78ef8f68ed37864f30c33c5ae17f90d9638fc（再署名前の手元のコミット）
- 受け取った指摘: Claude round 1（review 6384919340、request-changes）。must-fix 1 件（PR 本文の xtrace・allexport の項目を 2 行形式に）、nit 3 件（agent-gh:37 の「両立」の記述、失敗の筋の最終版の欠落、未知 provider の試験の欠落）
- 直したこと:
  - scripts/agent-gh:37 の終了コードの説明を「注入元の欠落・トークンファイルの指定（未対応）・ロール不一致」に直した（PR B で両立の判定が入るときに戻す）
  - `env_unknown_provider` を足した。`PELWAY_AGENT_TOKEN_PROVIDER=Env` で終了コード 3、fnox・検証・対象 gh のいずれも呼ばないことを固定する
  - 作業ログに「失敗の筋（round 6 の最終）」と「失敗の筋（round 8 の最終）」を足した
  - PR 本文の xtrace・allexport の項目を影響・対応の 2 行形式に直し、失敗の筋に未知 provider の筋を足した
- pr-size 超過への対応: round 2 の修正を入れると +826/-47 で上限（800）を超えたため一度停止し（Issue #1231 comment 7794964909）、hatai の決定（2026-12-17 13:41 JST、comment 7795370440。選択肢 1）で round 1〜5 の分割前の記録を削り round 6 以降に絞めた。過去の経緯は PR #1241 を参照する 1 行に留めた。削減後は +638/-47
- 未対応・判断待ち: なし
- 検証: `bash scripts/tests/agent-gh.test.sh` は `ok`（`env_unknown_provider` を含む。未知 provider を fnox に落とす変異で `FAIL env_unknown_provider: exit 0, want 3` と `fnox or gh was called` が出ることを確かめた）。`TMPDIR=/dev/shm/p1231-verify-r8 BUN_INSTALL_CACHE_DIR=/dev/shm/p1231-buncache-r8 mise run verify` は exit 0（`script-test: 105 tests ok`、489.64 秒）。この後の作業ログの削減は docs/worklogs/ の下だけの変更で、検証したコードは同じ

## 実装者メモ（round 9）

対象 head: f0e13cb99bda9e7db6ce97af24a5bccae1ccbfae（再署名前の手元のコミットの sha。push の後に agent-gh-resign が署名付きに付け替えるためリモートの sha は変わるが、tree は同じ）

## round 9（PR #1259 round 3）

- 対象 head: f0e13cb99bda9e7db6ce97af24a5bccae1ccbfae（再署名前の手元のコミット）
- 受け取った指摘: Codex のレビュー（review 6386490625、CHANGES_REQUESTED）の must-fix 2 件と文書のずれ nit 2 件。Claude（review 6385461494）は APPROVED
- 対応:
  - must-fix 1（実トークンの渡し方）: PR 本文「確認方法/検証」の実機手順から `PELWAY_AGENT_TOKEN=<短命トークン>` の指定を外し、配布側が環境に入れた値を `env` 経由でそのまま継承する形にした（fnox 設定の隔離と `pr view`・`git fetch` の確認は残す）。`docs/dev-environment.md` の QA 例も同じく継承する形にし、値をコマンドラインに書かない理由を明記した
  - must-fix 2（databaseId の試験）: `scripts/tests/agent-gh.test.sh` に `env_validation_bad_database_id` を足した。正しい login ・数値でない databaseId（`null`）を返す fixture で、終了コード 3・対象 gh が呼ばれない・検証は試みられたことを確かめる
  - nit（`docs/dev-environment.md` の `PELWAY_AGENT_TOKEN_FILE`）: 終了コード 3 で拒否するのは `env` プロバイダ選択時で、既定の `fnox` では変数を外して処理を続けることを明記した
  - nit（worklog の dev トークンの渡し方）: round 6 の最終版の確かめ方を実装に合わせて直し、PR 本文の同じ記述も揃えた
- 未対応・判断待ち: なし（Claude の非ブロッキング nit・受け入れ条件 1 のマージ前実測・#1252 移管分はスコープ外）
- 検証: `bash scripts/tests/agent-gh.test.sh` は `ok`（`env_validation_bad_database_id` を含む。scripts/agent-gh の databaseId 数値検査を外す変異で `env_validation_bad_database_id: exit 0, want 3` と `target gh was called` が出ることを確かめた）。`TMPDIR=/dev/shm/p1231-verify-r9 BUN_INSTALL_CACHE_DIR=/dev/shm/p1231-buncache-r9 mise run verify` は exit 0（`script-test: 105 tests ok`、444.11 秒）。なお一度 `TMPDIR=/tmp/p1231-verify-r9` で回して verify-run.test.sh だけ落ちたが、これは `/tmp` が world-writable（1777）で verify-run のディレクトリ鎖検査に拒否された環境起因で、前回どおり `/dev/shm`（755）に向けた再実行で通った

## 実装者メモ（round 10）

対象 head: 1dccf0d3c（merge コミット。再署名前の手元の sha。merge コミットは GitHub API では再現できず agent-gh-resign の対象外のため署名なしのまま残る。AGENTS.md が認める技術上の制限）

## round 10（PR #1259 競合解消）

- 対象 head: 1dccf0d3c（merge コミット。再署名前の手元の sha）
- 経緯: PR #1240（Issue #1233、agent-gh 適用範囲の明文化）が main にマージされ、PR #1259 が CONFLICTING になった。hatai の決定（2026-12-17 19:40 JST、Issue #1231 comment 7803261035）で競合解消を委託された。なお実機実測は済んでいる（PR #1259 comment 7802846188）
- 競合と解消:
  - `docs/dev-environment.md`: 同じ位置に main 側は「GitHub へのアクセスの tier」、この PR 側は「agent-gh のトークンプロバイダ」の新規セクションを足していて競合。両方とも独立した内容のため両方を残し、tier を先・プロバイダを後に並べた。pin テスト（PR #1240 の `agent-gh-scope-docs.test.sh`）が main 側の文言を固定しているため文言はどちらも変えていない
  - `docs/superpowers/specs/agent-team.md`: 役割表の実装・レビュー行で競合。認証列はこの PR の「`fnox` で呼び出しごとに発行、または `env` で短命トークンを注入」にし、レビュー行の責務列挙は main の「fleet 外の作成者の PR」を含む形にした（両方の意図を保持）
  - `AGENTS.md`: 自動マージで競合せず。#1240 の hard rule 明文化とこの PR の env provider の Guidance 行の両方が残っていることを確認
- 検証: `bash scripts/tests/agent-gh.test.sh` は `ok`。`TMPDIR=/dev/shm/p1231-verify-r10 BUN_INSTALL_CACHE_DIR=/dev/shm/p1231-buncache-r10 mise run verify` は exit 0（`script-test: 106 tests ok`、497.20 秒。PR #1240 の `agent-gh-scope-docs.test.sh` を含む。マージコミットの木で実行）

## 実装者メモ（round 11）

対象 head: 後続のコミットで記入（merge コミットは GitHub API では再現できず agent-gh-resign の対象外のため署名なしのまま残る。AGENTS.md が認める技術上の制限）

## round 11（PR #1260 競合解消）

- 対象 head: 後続のコミットで記入
- 経緯: PR A（PR #1259）が 2026-12-18 11:04 JST にマージされ（merge commit 873cf86d）、PR B の base は GitHub 側で main に切り替わったが head 7286a9ef は main と CONFLICTING になった。開発リードの指示で main を取り込んで競合を解消する。PR B は PR A の round 2・3 の修正と round 10 の競合解消が入る前の PR A（fdcbe272）に積んであったため、main との差にはそれらも含まれる
- 競合と解消:
  - `docs/dev-environment.md`（注入元の段落）: main 側は PR A の「`PELWAY_AGENT_TOKEN` のみ・ファイルは後続の PR」、この PR 側はファイル主形式。PR B の意図どおりファイル主形式の段落を取り、round 3 の nit で入った「既定の `fnox` プロバイダでは変数を外して処理を続ける」の記述を保った
  - `docs/dev-environment.md`（QA の呼び出し例）: ファイル主形式に合わせ、パスを環境から継承する形に揃えた。round 3 の must-fix（トークンの値をコマンドラインに書かない）の意図は保ち、例は `PELWAY_AGENT_TOKEN_PROVIDER=env` だけを明示する形にした
  - `docs/worklogs/issue-1231.md`: main 側（round 1〜5 を削った版）を土台に、PR B 側の round 7 のメモと記録を時系列どおり round 6 の後に挿入した。PR B 側に残っていた stash 競合のマーカー断片（pre-split 区画のもの）は main 側を土台にしたため消えた
  - `scripts/agent-gh`・`scripts/tests/agent-gh.test.sh`・`docs/superpowers/specs/agent-team.md`: 自動マージ。`scripts/agent-gh:37` の終了コード説明は main 側の「トークンファイルの指定（未対応）」が取られたが、PR B ではファイル注入が入り両立指定の拒否が実態のため、round 8 のメモの予告どおり「両立」に戻した。`env_file_injection_unsupported` はファイルの注入に置き換わったまま（復活していない）、round 2・3 の `env_unknown_provider`・`env_validation_bad_database_id` と fd 検査のファイル注入試験群の両方が残っていることを確かめた
- 残る論点（判断はしない）: main の「GitHub へのアクセスの tier」の表と文末は「Issue #1231 のロールごとの注入トークンは未提供」「#1231・#1232 のマージ後に追随する」のままである。この PR がマージされると注入トークンは提供済みになるが、参加経路の扱いは仕様の問題なのでこの PR では触らず、main に書かれた予定どおりマージ後の追随に委ねる
- 検証: 後続のコミットで記入
