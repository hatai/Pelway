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
  確かめ方: `env_dev_pr_view`・`env_validation_failed`・`env_review_pr_view`。出力・fake gh の env・validation の記録に値が無く、review token は `hosts.yml` にだけあること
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
