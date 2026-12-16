# Issue #1225 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: npm の `bun` が `bun lint` を持たない版に解決されると、`scripts/canary-bun.ts` が起動した本体が `package.json` の `lint` script に戻り、無限に再帰して `mise run client:verify` が終わらない
  確かめ方: `client/scripts/canary-bun.test.ts` で、`lint --no-script --help` が失敗する本体に対して wrapper が再帰を起こさず原因を示して exit 1 になることを確かめる。実装前の安定版 1.4.5 では、`/tmp` で `bun lint --help` が `error: Script not found "lint"` を返すことを確かめた
- 失敗の筋: 本体が `bun lint` を持つ canary でも、`package.json` に同じ名前の `lint` script があると script の解決が優先され、wrapper が自分自身へ戻る
  確かめ方: `client/scripts/canary-bun.test.ts` で、lint を持つ本体へ `--no-script` を付ければ script へ戻らず exit 0 になること、script へ戻す本体では再帰を止めることを確かめる
- 失敗の筋: `client/package.json` と `client/bun.lock` の版や sha512 がずれると、開発者ごとに違う本体が入り、lint の有無や挙動が環境で分かれる
  確かめ方: `bun install --frozen-lockfile` を通し、lock の `bun`・`@oven/bun-*` の sha512 を `npm view <名前>@<版> dist.integrity` の値と照合する
- 失敗の筋: Renovate が npm の `bun` を `bun lint` の無い安定版へ戻すと、同じ再帰が再発する
  確かめ方: `renovate.json` の `packageRules` で npm の `bun`・`@oven/bun-*`・`@types/bun` の自動更新を止め、理由を `description` に書く。`mise.toml` の bun を対象に入れないことは差分で確かめる
- 失敗の筋: 文書が安定版の `bun lint` を前提にしたままだと、後の保守で canary の pin を安定版へ戻し、同じ障害を再発させる
  確かめ方: ADR 0014 と `client/README.md` に、canary を使う理由・固定先・安定版へ戻す条件を書いた差分を確かめる
- 失敗の筋: `mise.toml` と `mise.lock` の bun まで変えると、install・fmt・check・test に使う mise の bun まで canary になり、検査対象外の挙動まで変わる
  確かめ方: 最終 diff に `mise.toml` と `mise.lock` が無いことを確かめる

## 失敗の筋（round 1 の最終）

- 失敗の筋: npm の `bun` が `bun lint` を持たない版に解決されると、wrapper が `package.json` の `lint` script へ再入し、`bun run lint` が終わらない
  確かめ方: catalog を `1.4.5-canary.20261215.1` に固定し、`client/scripts/canary-bun.test.ts` の `lint --no-script --help が失敗する本体では再帰させず、原因を示して exit 1 になる` で偽の再帰する本体に対する exit 1 と原因メッセージを確かめる。`client/bun.lock` の sha512 は npm の値と照合する
- 失敗の筋: canary 本体でも client の `package.json` に同名の `lint` script があると、Bun が組み込み lint より script を優先して wrapper へ戻す
  確かめ方: wrapper は probe と本実行の両方に `--no-script` を付ける。`lint を持つ本体では --no-script で script へ戻らず lint する` が偽の本体への引数を確かめ、`mise run client:verify` の `Linted 59 files` が実際の本体で通ることを確かめる
- 失敗の筋: probe が通っても本実行の本体が script へ戻すと、検査済みと違う経路で再帰する
  確かめ方: wrapper は `PELWAY_CANARY_BUN_REENTRY` を子プロセスへ渡し、再入時に `package.json` の script 経由であることを示して exit 1 にする。`lint --no-script --help が通っても本体が script へ戻すときは再帰を止める` で確かめる
- 失敗の筋: probe を client または repo root で実行すると、親の `package.json` に `lint` script がある環境では組み込み lint の有無を誤判定する
  確かめ方: `probeLintSupport` が `mkdtempSync` で作った一時ディレクトリに空の `package.json` を置き、`lint --no-script --help` をそこで実行することを `client/scripts/canary-bun.ts` で確かめる
- 失敗の筋: Renovate が npm の `bun` を `bun lint` の無い安定版へ戻すと、同じ再帰が再発する
  確かめ方: `renovate.json` の bun・npm manager 向け `packageRules` が `bun`・`@oven/bun-*`・`@types/bun` を無効化し、戻せる条件を `description` に書く。`mise.toml` を対象に入れないことを diff で確かめる
- 失敗の筋: 文書が安定版の `bun lint` を前提にしたままだと、後の保守で pin を安定版へ戻して同じ障害を再発させる
  確かめ方: ADR 0014 と `client/README.md` に、安定版 1.4.5 には `bun lint` が無いこと、固定先 `1.4.5-canary.20261215.1`、安定版へ戻す条件を書く。`grep -n "1.4.5-canary.20261215.1\|bun lint\|安定版" client/README.md docs/adr/0014-desktop-client-electron.md` で確認する
- 失敗の筋: `mise.toml` と `mise.lock` の bun まで変えると、install・fmt・check・test に使う mise の bun まで canary になり、検査対象外の挙動まで変わる
  確かめ方: `git diff --name-only origin/main...HEAD` に `mise.toml` と `mise.lock` が無いことを確かめる

## 実装者メモ（round 1）

対象 head: 8986c36bdcac6503aac45a1c03233fd4ca52d60f

1. 詰まった箇所: 手順 4: lint を持つ canary でも client/package.json の lint script が優先され、fake binary では再帰を止められても実際の wrapper が自分へ戻った。probe と本実行に --no-script を付け、probe は lint script の無い一時ディレクトリで行う形にした。手順 6: sandbox の /tmp の所有者が uid 65534 で verify-pelway の所有者検査に当たったため、検査を弱めず、issue-305 と同じく同じ実行シェルで作った /dev/shm/p1225-verify を TMPDIR にして verify をやり直した。
2. 曖昧だった文: 「`client/scripts/canary-bun.ts` に、起動する本体が `bun lint` を持たないときは再帰せずに、原因を示すメッセージですぐ失敗する守りがあり、試験で確かめている → 試験の出力」（Issue #1225「受け入れ条件」）
3. 仮定と解釈: 「`bun lint` を持つ」は、`--help` がどこかで出ることではなく、client の package.json がある場所でも `--no-script` で組み込み lint を起動できることと解釈した。`@types/bun` は npm の latest が 1.4.5 で `bun check` が通るため変えない。Renovate は `bun` と `@oven/bun-*` だけでなく `@types/bun` も止め、型と本体の組を手動で確かめるまで動かないようにした。client/package.json は bun.lock と一緒に bun manager へ分類されうるため、rule は bun・npm 両方の manager に当てた。implement-issue の既定では実装者がレビューを委託するが、12/16 14:2x JST の指示はこの PR 作成回に限りレビュー委託・Ready 化・マージ・automerge・CI 再実行を開発リードに戻すと定めるため、ここでは行わない。
4. 足りなかった情報・検証手段: npm の `bun` の optionalDependencies は `1.4.5-canary.20261215.1+835db4a` と build metadata を持つが、lock の個別の `@oven/bun-*` エントリは metadata の無い版で書かれる。照合には metadata を外した版で `npm view <名前>@1.4.5-canary.20261215.1 dist.integrity` を使った。
5. 改善案: `docs/dev-environment.md`に 2 つ足す。「mr boxington（mbx）について」には「agent-sandbox の cache disk が 50 GiB を下回ると mbx の managed target が回収され、verify の cargo コンパイルが `No such file or directory` で失敗することがある。残った cargo・rustc・mise を止めて再実行する」。verify の環境の説明には「sandbox の `/tmp` の所有者が uid 65534 のときは verify-pelway の所有者検査に当たる。検査を弱めず、同じ実行シェルで作った `/dev/shm` のディレクトリを TMPDIR にする例を issue-305 の作業ログで確かめる」。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`.agents/skills/diagnosing-bugs`、`ja-text-communication`（repo 外。手順の根拠にはしない）

## 失敗の筋の見直し（round 2）

- 失敗の筋: Bun が package.json の script を起動するとき、script 本体を起動する `/usr/bin/bash` の `posix_spawn` が失敗すると、stderr に失敗を出しながら Bun 自体は exit 0 を返し、lint の失敗が `client:verify` と `verify-static` に伝わらない
  確かめ方: 値の合計が 2,092,700 バイトの環境変数を載せる。stable 1.4.5 は `error: Failed to run script lint due to error:`、canary 1.5.0 は `error: Failed to run script lint:` を出し、どちらも `E2BIG: /usr/bin/bash: Argument list too long (posix_spawn())` のまま status 0 だった
- 失敗の筋: round 1 の `--no-script` だけでは、外側の `bun run lint` が `node scripts/canary-bun.ts lint` の script 本体を起動できない場合を防げない。この場合 wrapper は始まらないので、wrapper 側の検出では拾えない
  確かめ方: 実際の client に同じ大きさの環境変数を載せて `bun run lint` を起動すると、stderr が `$ node scripts/canary-bun.ts lint`、`error: Failed to run script lint due to error:`、`E2BIG: /usr/bin/bash: Argument list too long (posix_spawn())` でも status 0 だった
- 失敗の筋: 通常の script 失敗や lint・fmt・check・test の非 0 が、mise の run 配列や depends で捨てられるなら、同じく検査が成功に見える
  確かめ方: 実際の `client/package.json` の lint を一時的に exit 42 に変えた切り分けでは、`bun run lint`・`mise run client:verify`・`mise run verify-static` がいずれも exit 42 だった。最終形では canary の本体を一時的に exit 42 の偽の実行ファイルへ差し替え、`node scripts/canary-bun.ts lint` の段で `client:verify` と `verify-static` がいずれも exit 42 になることを確かめる。fmt・check・test は最小 fixture でそれぞれ exit 1 になることを確かめる
- 失敗の筋: stable と canary で `error: Failed to run script lint due to error:` と `error: Failed to run script lint:` のように文言が少しずれると、片方だけの文字列照合では検出を外す
  確かめ方: 共通する行頭の `error: Failed to run script lint` と `posix_spawn()` の両方を検出条件にし、偽の本体は canary 側の文言で確かめる

## 失敗の筋（round 2 の最終）

- 失敗の筋: Bun が package.json の script 本体の起動に失敗したのに exit 0 を返すと、lint の失敗が `client:verify`・`verify-static` に伝わらず、後続の check と test が走ってジョブが成功に見える
  確かめ方: `client:verify` の lint を `node scripts/canary-bun.ts lint` の直接起動に変え、Bun の package script 解決を検査経路から外す。`scripts/tests/client-verify-lint-direct.test.sh` は、変更前は `client:verify` の `bun run lint` で FAIL（赤）、変更後は `client-verify-lint-direct: ok`（緑）だった。verify の依存を辿ったとき `bun run` を使う task は `client:verify` だけで、`client:dev` は verify の外なので変えていない
- 失敗の筋: `--no-script` が将来の Bun で効かなくなったり package script へ戻ったりすると、内側でも失敗が exit 0 に化ける同じ事態が再発する
  確かめ方: wrapper は子プロセスの stderr を利用者へ返しつつ、行頭の `error: Failed to run script lint` と `posix_spawn()` がそろって status 0 の場合を exit 1 に直す。`client/scripts/canary-bun.test.ts` の `bun が script の起動失敗を exit 0 で返すときは exit 1 にする` が、偽の本体に対して wrapper の exit 1 と stderr の両方を確かめる
- 失敗の筋: 通常の script 失敗や fmt・check・test の非 0 が mise の run 配列や depends で捨てられるなら、lint の起動方法を変えても検査全体は成功に見える
  確かめ方: lint を一時的に exit 42 にした実際の client で、変更前は `bun run lint`・`mise run client:verify`・`mise run verify-static` がいずれも exit 42 だった。最終形では canary の本体を一時的に exit 42 の偽の実行ファイルへ差し替え、`client:verify` と `verify-static` がいずれも exit 42 だった。fmt・check・test は最小 fixture でそれぞれ exit 1 だった
- 失敗の筋: wrapper が stderr を捕捉しても利用者へ出さなければ、失敗の原因が分からず、終了コードだけが残る
  確かめ方: wrapper は捕捉した stderr をそのまま `process.stderr` へ書き、Bun が失敗を exit 0 で返す出力を検出したときは `canary-bun: bun が script の起動失敗を exit 0 で返したため失敗として扱う` を添える。回帰試験が stderr の両方を確かめる

## 実装者メモ（round 2）

対象 head: 5414b54cc8b1c430ce42c475389a6db635b49bd5

1. 詰まった箇所: 手順 4: 直接失敗させた lint は `bun run lint`・`mise run client:verify`・`mise run verify-static` のすべてで非 0 に伝わり、報告の症状を再現しなかった。値の合計が 2,092,700 バイトの環境変数で E2BIG を再現すると、stable 1.4.5 と canary 1.5.0 は script 起動失敗を stderr に出しながら status 0 を返した。最初は wrapper 側の stderr 検査で直せると読んだが、実際の client へ同じ環境を載せると外側の `bun run lint` が `node scripts/canary-bun.ts lint` を起動する前に失敗し、wrapper が始まらないことが分かった。そこで verify から package script 経由を外す直し方に変えた。
2. 曖昧だった文: 「lint（と fmt・check・test の各段）が失敗したら、client:verify と verify-static が 0 以外で終わるようにする。」（12/16 15:0x JST の修正指示）
3. 仮定と解釈: この文は mise の各段へ新しい並列実行や失敗許容を入れよという意味ではなく、終了コードが消える層を切り分け、その層を検査経路から外すか fail-closed にする意味と解釈した。`bun run lint` では script 本体の起動失敗時に script が始まらず、script 側では直せないため、`client:verify` は `node scripts/canary-bun.ts lint` を直接起動する。wrapper の stderr 検査は `--no-script` が将来効かなくなった場合の防御として残し、通常の lint 指摘まで失敗に拡大しないよう行頭の `error: Failed to run script lint` と `posix_spawn()` の両方に限った。fmt・check・test は package script 起動ではないため、最小 fixture の非 0 伝播の確認に留めた。
4. 足りなかった情報・検証手段: CI の環境変数の大きさは読めないため、E2BIG は環境変数を載せた直接起動で再現した。sandbox では exec ごとに `/dev/shm` が新しい tmpfs になるため、最終の `mise run verify` は `mkdir -p /dev/shm/p1225-verify` と同じ shell で `TMPDIR=/dev/shm/p1225-verify` を付けて実行した。lint の非 0 伝播は、canary の本体を一時的に exit 42 の偽の実行ファイルへ差し替え、復帰を確かめた上で `client:verify` と `verify-static` の exit 42 を見た。
5. 改善案: `docs/dev-environment.md` の verify の環境の説明に「sandbox では `/dev/shm` が exec ごとに新しい tmpfs になる。TMPDIR に使うときは verify と同じ shell で作る」を足す。Bun 本体が script 本体の `posix_spawn` 失敗を非 0 に写すかは、upstream への報告を別 Issue で検討する。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`.agents/skills/diagnosing-bugs`、`.agents/skills/tdd`（seam: `canary-bun.ts` を CLI プロセスとして起動する境界）、`.agents/skills/pr`、`ja-text-communication`（repo 外。手順の根拠にはしない）

## main の取り込み（round 外）

対象 head（検証した merge commit）: b759ee97d02539cdf3eb7b6180acaf33e08909b8

- 12/16 18:4x JST の指示で、origin/main `212d62d59f31b563760e6b0e68121abf822df8d9` を merge で取り込んだ。競合はなかった。
- 取り込み後の tree で `TMPDIR=/dev/shm/p1225-verify-main mise run verify` を実行し、exit 0、`script-test: 105 tests ok`、`Finished in 484.50s` だった。`grep -nE 'FAIL|ERROR'` の出力は無い。sandbox では `/dev/shm` が exec ごとに新しい tmpfs になるため、ディレクトリ作成と verify を同じ shell で実行した。検査ゲートは飛ばしていない。
