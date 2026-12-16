# Issue #1221 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `.github/workflows/` の runs-on に Checklane のラベルが 1 つでも残り、その job が「Set up runner」で落ちる。
  確かめ方: `git grep -n 'runs-on: checklane' -- .github/workflows` が何も出さない。
- 失敗の筋: runs-on 以外の行（ジョブ名・必須チェック名・needs・steps）が変わり、必須チェックが外れる。
  確かめ方: `git diff -U0` の変更行が runs-on の 18 行と `scripts/tests/verify-trigger.test.sh` の 1 行だけである。
- 失敗の筋: `scripts/tests/verify-trigger.test.sh` が script-test の runs-on を Checklane のラベルに固定していて、PR の verify が落ちる。
  確かめ方: `bash scripts/tests/verify-trigger.test.sh` が FAIL を出さずに exit 0。
- 失敗の筋: 戻すときにどの行がどのラベルだったか分からなくなる。
  確かめ方: PR 本文に変更前のラベル（2 vCPU 16 行・4 vCPU 2 行）の行番号つきの一覧がある。

## 経緯

- Checklane のクレジット切れ（2026-12-16 12:32 JST ごろから）への一時対応。hatai の指示（2026-12-16 13:11 JST・13:12 JST）。
- リポジトリ変数での切り替えはできない（runs-on が文字列で直接書かれている）。
- `.github/jactionlint.yaml` の self-hosted-runner のラベル一覧は、戻すときに要るので残した。
- `uses:` は変えていないので `actions.lock` の再生成は要らない。

## 失敗の筋の見直し（round 2）

- 失敗の筋: Ubuntu 24.04 の GitHub-hosted runner では AppArmor が非特権 user namespace を制限し、入れ子の bwrap が作れない。
  確かめ方: `bash scripts/tests/verify-trigger.test.sh` が script-test の 3 ジョブに `sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0` の step があることを確かめる。
- 失敗の筋: runner の HOME に `.ssh` や git identity が無く、agent-sandbox の試験が sandbox の検査ではなくホスト環境の差で落ちる。
  確かめ方: `scripts/tests/agent-sandbox.test.sh` が `.ssh` を一時 fixture として用意し、git identity は一時リポジトリの local config にだけ入れる。
- 失敗の筋: CI の `CARGO_TARGET_DIR` が probe の sandbox の外を指し、cargo probe が read-only で落ちる。
  確かめ方: 外側を指す `CARGO_TARGET_DIR` では `cargorc=101`、probe 内へ隔離すると `cargorc=0` になることを入れ子の sandbox で確かめる。
- 失敗の筋: 深い JSON の扱いが Python の `json.loads` の実装・再帰制限に依存し、「入れ子が深すぎます」が出ない。
  確かめ方: `scripts/red-check HEAD --keep scripts/tests/review-context-scan.test.sh -- bash scripts/tests/review-context-scan.test.sh` が `malformed_deep_json_boundary` で落ち、新しい実装では Python 3.11/3.12/3.13 で `bash scripts/tests/review-context-scan.test.sh` が通る。
- 失敗の筋: 送信 deadline の試験が 2 回目の fnox にも 25 秒を使い、共有 deadline を越えた待ちと正しい 40 秒の終了を 5 秒の余裕だけで見分けている。
  確かめ方: `cargo nextest run -p pelway-agent-watch --test once send_deadline_covers_secrets_and_curl --locked --profile ci` が約 40 秒で通り、共有 deadline を外した形では 50 秒を超える入力になっている。


## 失敗の筋（round 2 の最終）

- 失敗の筋: script-test ジョブ以外にも user namespace を許す step が広がり、CI のカーネル攻撃面が必要以上に広がる。
  確かめ方: `scripts/tests/verify-trigger.test.sh` が script-test の 3 ジョブの step 名・順序・run を固定し、ほかの実行キーを許さない。
- 失敗の筋: `.ssh` の一時 fixture が既存のディレクトリや中身を消す。
  確かめ方: `scripts/tests/agent-sandbox.test.sh` は `.ssh` が無いときだけ作り、作ったときだけ `rmdir` する。中身があるときは消えない。
- 失敗の筋: JSON の深さの前検査が、文字列の中の括弧を入れ子と数えて正常なセッションを測定不能にする。
  確かめ方: `json_nesting_too_deep` は引用符とエスケープを追跡する。`bash scripts/tests/review-context-scan.test.sh` が通る。
- 失敗の筋: 送信 deadline の試験が緩くなり、共有 deadline を外しても通る。
  確かめ方: 2 回目の fnox を 60 秒にし、共有 deadline が無い形は 50 秒を超える。`send_deadline_covers_secrets_and_curl` は正しい実装で約 40 秒に収まることを確かめる。

## 実装者メモ（round 2）

対象 head: 8c44e976bc22b60d65cc6999cb6b3a9400bba842

1. 詰まった箇所: 手順 4: agent-sandbox の本体試験は現在の sandbox では host-only で skip になり、CI ログ取得も指示で限られたため、入れ子の sandbox での部分再現に分けた。
2. 曖昧だった文: 「試験の意味（secrets の取得と curl を合わせた締め切りを守ること）を保ったまま安定させる」（T3 Code の修正依頼）
3. 仮定と解釈: Ubuntu 24.04 runner の使い捨て VM でだけ user namespace を許す step は CI の信頼境界を広げないと解釈し、試験 skip より実測を選んだ。本番の 40 秒 deadline は変えず、試験入力で共有 deadline の有無を分離した。Issue 本文の「steps は変えない」条件より、この round の修正依頼にある sysctl step を足す候補を優先した。
4. 足りなかった情報・検証手段: GitHub runner 上の正確な Python ビルドごとの `json.loads` の挙動と、sandbox 外のホストで `scripts/tests/agent-sandbox.test.sh` を通しで動かす手段。この host の `/tmp` は `nobody` 所有で、TMPDIR なしの `mise run verify` は既存の `.agents/skills/verify-pelway/verify-run.test.sh` だけに落ちた。`TMPDIR=/dev/shm/pelway-verify-tmp-issue1221-$$ mise run verify` は exit 0（`script-test: 104 tests ok`、408.66 秒）、`mise run pr-size` は exit 0（`pr-size: +146 / -33`）。push 後の resign は `.github/workflows/verify.yml は .github/workflows/ 配下の変更（現在の App 権限では再現できない）` と出し、実装 commit は署名なしのまま（技術的制約）。
5. 改善案: `docs/dev-environment.md`の「CI（GitHub Actions）」に「script-test ジョブは Ubuntu 24.04 の user namespace 制限を job 内でだけ緩める」を足す

使ったスキル: `.agents/skills/implement-issue`, `mbx`（cargo/nextest の経路確認）

既定からの逸脱: `.agents/skills/implement-issue` 手順 8（レビューの委託）。hatai の T3 Code 修正依頼がこの round ではレビューと QA を開発リードが立てると明示したため、この round では委託しない。

## 失敗の筋の見直し（round 3）

- 失敗の筋: `ubuntu-latest` は現在 Ubuntu 26.04 を指し、sysctl だけでは `bwrap-userns-restrict` の `unpriv_bwrap` profile が nested bwrap に必要な capability を拒否する。
  確かめ方: AppArmor upstream の profile は、bwrap の子から capability を奪うために `unpriv_bwrap` を重ね、`audit deny capability` を置く（https://github.com/apparmor/apparmor/blob/master/profiles/apparmor/profiles/extras/bwrap-userns-restrict ）。script-test の step は profile を外したあと nested bwrap の probe を実行し、`scripts/tests/verify-trigger.test.sh` が run を固定する。
- 失敗の筋: runner の `timeout` が SIGKILL を process group に届けない実装だと、shell script の fake fnox / curl が起動した外部 `sleep` だけが残り、Rust の `.output()` が stdout の pipe の EOF を待って共有 deadline を超える。
  確かめ方: CI で旧 shell fixture が示した 85.062 秒は入力の 25+60 秒、round 2 の 50.066 秒は 25+25 秒と一致する。Ubuntu 26.04 の uutils coreutils には同じ症状の upstream issue がある（https://github.com/uutils/coreutils/issues/15768 ）。fake を Python の単体プロセスに変えたあとは `send_deadline_covers_secrets_and_curl` が 40.044 秒で通る。
- 失敗の筋: deadline 試験の時間上限を runner の遅さと誤って広げ、原因の切り分けを隠す。
  確かめ方: 45→50 秒の根拠は runner の遅さではなく fake の孫プロセスだったため、上限は 45 秒に戻す。共有 deadline が無い入力を現在の単体プロセス fixture に当てると、fnox 側は 1 回目の 25 秒と、30 秒で止まる 2 回目で約 55 秒、curl 側は約 54 秒になる。旧 shell fixture で観測した 85 秒は外部 `sleep` の孫を待つ構造による値で、45 秒の上限でいずれも検出できる。

## 失敗の筋（round 3 の最終）

- 失敗の筋: AppArmor の profile を外す対応が script-test 以外に広がり、使い捨て VM の防御を必要以上に弱める。
  確かめ方: `scripts/tests/verify-trigger.test.sh` が `Allow unprivileged user namespaces` の step を script-test の 3 ジョブだけに固定し、step の run に profile の解除と nested probe を写す。
- 失敗の筋: nested probe が効いていないのに script-test まで進み、失敗の場所が分かりにくい。
  確かめ方: step の最後で `bwrap --unshare-user ... -- /usr/bin/bwrap ... -- /usr/bin/true` を実行し、nested bwrap を作れなければその step で落ちる。同じコマンドはこの作業 sandbox 内で exit 0 を確かめた。
- 失敗の筋: fake fnox / curl が shell と外部 `sleep` の孫プロセスを持ち、deadline ではなく timeout の process group の実装差を測る。
  確かめ方: fake fnox / curl は Python プロセス内で `time.sleep` する。`cargo nextest run -p pelway-agent-watch --test once --locked --profile ci` が 89 件 pass、deadline 試験は 40.069 秒。
- 失敗の筋: deadline 試験を安定させるために共有 deadline の検査が緩む。
  確かめ方: 時間上限は 45 秒に戻し、正しい実装は約 40 秒、共有 deadline が無い入力は現在の fixture で fnox 側約 55 秒・curl 側約 54 秒になる。85 秒は旧 shell fixture での観測値である。

## 実装者メモ（round 3）

対象 head: 6d5d11d3d51ab7b02b71b4d585a03a321a75121a

1. 詰まった箇所: 手順 4: CI のログは指示どおり取得せず、開発リードが写した抜粋・GitHub の upstream source・ローカルの再現だけで切り分けた。nested bwrap は sandbox の中の手元では動くため、Ubuntu の AppArmor profile の有無が環境差になる。
2. 曖昧だった文: 「実装が期限を守っていないなら、それを報告に書いて止まる」（T3 Code の修正依頼）
3. 仮定と解釈: 85 秒は実装の共有 deadline 計算ではなく、fake の shell script が外部 `sleep` を孫に持つことに起因すると判断した。本物の curl・fnox は少なくとも shell script ではなく ELF executable で、試験が測る対象は外部コマンド本体を共有 deadline で止めることなので、fake を単体プロセスに直すのは試験側の修正と解釈した。ただし `crates/pelway-agent-watch/src/io.rs` の「子と孫ごと」という記述は timeout の実装依存で、Ubuntu 26.04 の uutils coreutils では今の形にはならない。この記述と実装の挙動を変えるかは実装の挙動の変更になるため開発リードの判断に残し、この round では変えていない。`ubuntu-latest` は actions/runner-images の README では Ubuntu 26.04 を指す。初動の Ubuntu 24.04 という前提は現在のラベルに合わない。
4. 足りなかった情報・検証手段: AppArmor profile を外すコマンドは WSL に AppArmor が無いためローカルでは通しで試せない。profile の内容と既報告の repro から作り、probe が構文上通ることと nested bwrap がこの sandbox 内で動くことは確かめた。`scripts/tests/agent-sandbox.test.sh` がローカルで SKIP になる理由は、T3 の実装プロセス自体がすでに `PELWAY_AGENT_SANDBOX=1` の中にあり、この試験が `$HOME` と `~/.t3/worktrees` に直接 fixture を作る host-only 試験だからである。sandbox の内側ではそれらは read-only で、外側の wrap の検査を汚さないため skip する。WSL の kernel 自体には `kernel.apparmor_restrict_unprivileged_userns` が無く、単純な nested bwrap は動く。`TMPDIR=/dev/shm/pelway-verify-tmp-issue1221-round3 mise run verify` は exit 0（`script-test: 104 tests ok`、438.24 秒）、`mise run pr-size` は exit 0（`pr-size: +282 / -49`）。実装 commit は workflow 変更のため再署名できず、`agent-gh-resign` は `.github/workflows/verify.yml は .github/workflows/ 配下の変更（現在の App 権限では再現できない）` を出して署名なしのままにした。
5. 改善案: 送信 deadline を timeout(1) の process group 仕様に依存せず Rust 側で process group を管理する方式を別 Issue で検討する。あわせて `io.rs` の「子と孫ごと」の記述を実際の保証に合わせる。

使ったスキル: `.agents/skills/implement-issue`, `.agents/skills/write-pull-request`, `mbx`（cargo/nextest の経路確認）

既定からの逸脱: `.agents/skills/implement-issue` 手順 8（レビューの委託）。hatai の T3 Code 修正依頼がこの round でもレビューと QA を開発リードが立てると明示したため、この round では委託しない。

## 失敗の筋の見直し（round 4）

- 失敗の筋: `~/.ssh` が無い runner で空の `.ssh` だけを作ると、SSH mask が外れていても内側と外側の両方が空になり、`ssh masked` が偽陽性になる。
  確かめ方: `.ssh` の有無に関係なく `mktemp` で非秘密の目印ファイルを作り、ホストでは内容を読め、sandbox の内側では読めないことを確かめる。マスクを外した変異では `SSH-SEE` になる。
- 失敗の筋: SSH fixture の片付けが、利用者がもともと持っている `.ssh` のファイルやディレクトリを消す。
  確かめ方: 片付けでは試験が作った目印ファイルだけを消し、`.ssh` は試験が作った場合だけ `rmdir` する。既存のファイルは読み書きしない。
- 失敗の筋: nightly の `mise run verify-test` も同じ script-test を実行するのに、verify の script-test だけに AppArmor の緩和を足して、マージ後の nightly に同じ nested bwrap 失敗を残す。
  確かめ方: nightly の test ジョブにも `mise run verify-test` の前に同じ run を置き、`bash scripts/tests/verify-trigger.test.sh` が step の順序と run を固定する。
- 失敗の筋: user namespace / AppArmor の緩和を step 名だけで探すと、同じ run を別名で足した場合に検査をすり抜ける。
  確かめ方: 全 job の run を走査し、`apparmor` または `apparmor_restrict_unprivileged_userns` を含むものを数える。許す job は verify の script-test 3 ジョブと nightly の test だけに限定し、許可外の job に置く negative mutation で FAIL になることを確かめた。
- 失敗の筋: PR 本文や workflow の説明が、secrets を使う job と AppArmor を緩める job の境界を曖昧にし、戻し方を間違える。
  確かめ方: `verify.yml` のコメントでは secrets を使うのが Trunk Dynamic CI と static / test result upload に限られること、AppArmor を緩める script-test job では secrets を使わないことを書く。PR 本文では PR 全体の revert と runner label だけを戻す手順を分け、label だけを戻す場合は足した 4 つの step と `verify-trigger.test.sh` の期待値も戻すと書く。

## 失敗の筋（round 4 の最終）

- 失敗の筋: SSH mask の検査が `.ssh` の有無や既存の中身に依存し、runner 差で偽陽性・偽陰性になる。
  確かめ方: 目印ファイルは常に試験が作り、ホストで `sbx-ssh-probe` を読めることを先に確かめる。sandbox 内で読めた場合だけ FAIL にする。
- 失敗の筋: SSH fixture が既存の SSH データを壊す。
  確かめ方: 目印ファイル名は `mktemp` で一意にし、削除するのはそのパスだけ。`.ssh` の `rmdir` は試験がディレクトリを作ったときだけで、中身が残れば失敗して終わる。
- 失敗の筋: AppArmor / user namespace の緩和が許可外の job に広がる。
  確かめ方: `scripts/tests/verify-trigger.test.sh` が run の内容から緩和を検出し、verify では `script-test-1,script-test-2,script-test-3`、nightly では `test` だけを許す。verify の `static` と nightly の `hk-all` に同じ run を置く mutation は FAIL になる。
- 失敗の筋: nightly だけ step の run が verify とずれ、片方では profile 解除や nested probe が効かない。
  確かめ方: verify の 3 ジョブと nightly の test に同じ pinned run を要求し、nightly 側では `mise run verify-test` の直前に置く。
- 失敗の筋: workflow / PR 本文の説明と実際の secrets の使われ方がずれる。
  確かめ方: secrets の参照は `dynamic-ci`・`upload-static-results`・`upload-test-results` にだけあり、nightly には無いことを workflow で確かめた。コメントと PR 本文はその境界に合わせる。

## 実装者メモ（round 4）

対象 head: a148ee2e7345cedeaa54d3f1416e9c0ed0d1063b

1. 詰まった箇所: 手順 9: `~/.ssh` がすでにある場合の扱いはレビューでは「検討する」に留まっていたため、既存の中身に依存も変更もしない形を選ぶ必要があった。nightly には GitHub secrets の参照が無いことを workflow で確かめてから verify と同じ緩和を閉じ込めた。
2. 曖昧だった文: 「既存の中身に頼らずに目印で確かめられるか検討する」（round 1 レビューのまとめ）
3. 仮定と解釈: `.ssh` が無い場合だけでなく、既にある場合も試験側が非秘密の目印を作れば、既存の内容を変えずに mask の有無を確かめられると解釈した。`mktemp` の目印を消すだけなら既存の SSH データに触れない。step 名ではなく run の内容を許可 job で制限する方が、名前を変えた回避に強いと解釈した。
4. 足りなかった情報・検証手段: この作業プロセスは `PELWAY_AGENT_SANDBOX=1` の内側なので、`scripts/tests/agent-sandbox.test.sh` 本体はローカルでは host-only 試験として SKIP になる。代わりに小さな再現で、ホストでは `sbx-ssh-probe`、正規の sandbox 内では `SSH-HIDDEN`、マスクを外した変異では `SSH-SEE` になることを確かめた。nightly 本体は schedule / manual の workflow なのでローカルでは実行せず、`jactionlint` と `verify-trigger.test.sh` の pin で確かめた。`TMPDIR=/dev/shm/pelway-verify-tmp-issue1221-round4 mise run verify` は exit 0（`script-test: 104 tests ok`、399.24 秒）、`mise run pr-size` は exit 0（`pr-size: +363 / -54`）。実装 commit は workflow 変更のため再署名できず、`agent-gh-resign` は `.github/workflows/nightly.yml` と `.github/workflows/verify.yml` が `.github/workflows/` 配下の変更で再現できないと出して署名なしのままにした。
5. 改善案: host-only の sandbox 試験をローカルで再現しやすいよう、sandbox の外で試験する手順を `docs/dev-environment.md` に置くか、専用の opt-in 検査入口を検討する。

使ったスキル: `.agents/skills/implement-issue`, `.agents/skills/write-pull-request`

既定からの逸脱: `.agents/skills/implement-issue` 手順 8（レビューの委託）。hatai の T3 Code 修正依頼がこの round でもレビューと QA を開発リードが立てると明示したため、この round では委託しない。

## 失敗の筋の見直し（round 5）

- 失敗の筋: `.ssh` が無いと判定した直後に別プロセスが同じディレクトリを作ると、`mkdir -p` が成功し、試験が自分のものではないディレクトリを `chmod 700` し、終了時に `rmdir` する。
  確かめ方: `mkdir -m 700`（`-p` なし）がこの試験プロセスで作成に成功したときだけ `ssh_dir_created=1` を立てる。すでに存在するディレクトリや同時に別プロセスが作ったディレクトリではフラグを立てず、モード変更と削除の対象から外す。
- 失敗の筋: AppArmor / user namespace の緩和の走査が verify.yml と nightly.yml だけだと、secrets や `id-token: write` を持つほかの workflow に同じ緩和を足しても検出しない。
  確かめ方: `.github/workflows/*.yml` 全体を同じ式で数え、verify.yml では script-test 3 ジョブ、nightly.yml では test、それ以外の workflow では 0 件を要求する。verify の static・nightly の hk-all・codeql の analyze に置く negative mutation で検出する。
- 失敗の筋: 旧 shell fixture で測った 85 秒と、現在の単体プロセス fixture で共有 deadline を外したときの想定時間を同じ値のように書き、deadline 試験の検出力を読み違える。
  確かめ方: 現在の fixture では fnox 側約 55 秒（25 秒 + 30 秒）・curl 側約 54 秒と書き、85 秒は旧 fixture の観測値と書き分ける。

## 失敗の筋（round 5 の最終）

- 失敗の筋: SSH fixture が別プロセスの `.ssh` を自分が作ったものと誤認し、権限や存在を壊す。
  確かめ方: `mkdir -m 700` の成功だけを削除対象の根拠にする。temp HOME の確認では、`.ssh` が無い場合は `flag=1`・mode 700、既存の場合は `flag=0`・mode 755 のままだった。
- 失敗の筋: AppArmor / user namespace の緩和が許可していない workflow や job に広がる。
  確かめ方: `scripts/tests/verify-trigger.test.sh` が `.github/workflows/*.yml` を走査し、verify.yml の `script-test-1,script-test-2,script-test-3` と nightly.yml の `test` 以外では 0 件を要求する。許可外の 3 か所に置く mutation は FAIL になる。
- 失敗の筋: 85 秒の説明が旧 fixture の観測値と現在の fixture の想定値を混ぜ、deadline 試験の意味を誤解させる。
  確かめ方: worklog と PR 本文で、現在の fixture の想定は fnox 側約 55 秒・curl 側約 54 秒、85 秒は旧 shell fixture の観測値と書き分ける。

## 実装者メモ（round 5）

対象 head: 853d380e867429ec030b123440681dd01fc1603f

1. 詰まった箇所: 手順 9: `.ssh` 作成競合はタイミング依存で本体試験から確率的にしか再現しないため、`mkdir` の成否が一回の操作で決まる形に所有権の判定を閉じ込め、境界状態を temp HOME で確かめる必要があった。
2. 曖昧だった文: 「.github/workflows/*.yml 全体を同じ式で数え、許可外のファイルでは空を要求する形にする」（T3 Code の修正依頼）
3. 仮定と解釈: `apparmor` の部分一致は sysctl key と `apparmor_parser` の両方を含むため、冗長な代替を足さず同じ検出範囲になると解釈した。許可外 workflow の判定は workflow ファイル名に紐付け、verify.yml・nightly.yml 以外では 0 件を要求した。85 秒は旧 fixture で測った値で、現在の fixture の fnox 側は 1 回目の 25 秒と 2 回目の 30 秒の上限で約 55 秒と解釈した。
4. 足りなかった情報・検証手段: 本体の agent-sandbox 試験はこの作業プロセスが `PELWAY_AGENT_SANDBOX=1` の内側なのでローカルでは SKIP になる。代わりに実際のファイルから作成部分を取り出し、temp HOME で `.ssh` が無い場合（`flag=1`・mode 700）と既存の場合（`flag=0`・mode 755 のまま）を確かめた。`bash scripts/tests/verify-trigger.test.sh` は exit 0。`TMPDIR=/dev/shm/pelway-verify-tmp-issue1221-round5 mise run verify` は exit 0（`script-test: 104 tests ok`、403.93 秒）、`mise run pr-size` は exit 0（`pr-size: +440 / -54`）。実装 commit 4a84cae95dd6462eaa1ae1830f5104a3c2ca48de は `agent-gh-resign` で署名付きの 853d380e867429ec030b123440681dd01fc1603f に付け替わった。
5. 改善案: `scripts/tests/agent-sandbox.test.sh` の SSH fixture 判定を小さな helper に切り出し、競合の境界状態を host-only の本体試験とは別に script-test で直接検査できるようにする。

使ったスキル: `.agents/skills/implement-issue`, `.agents/skills/write-pull-request`

既定からの逸脱: `.agents/skills/implement-issue` 手順 8（レビューの委託）。hatai の T3 Code 修正依頼がこの round でもレビューと QA を開発リードが立てると明示したため、この round では委託しない。
