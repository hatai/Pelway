---
name: audit-release
description: "Use when サーバーかデスクトップのリリースの前に、前のリリースからの変更を出してよいかを監査するとき。版を上げる前、リリースのタグを打つ前、配布物を作る前に使う。Keywords: リリース前の監査, release audit, リリースの可否, desktop-v タグ"
---

# Audit Release

リリースの範囲の全ファイルをゲートに振り分け、ゲートごとの結果を、発火しなかったものも含めて報告する。見なかったことと、見て問題が無かったことを、報告で区別できるようにするためである。

このスキルは監査だけを行う。版の変更、タグ、配布はしない。出すかどうかは、報告を読んだ hatai が決める。

## 1. 範囲を決めて、数える

作業ツリーが空（`git status --porcelain` の出力が無い）であることを確かめる。空でなければ、監査した内容と出す内容が食い違うので、先にコミットするか、出すコミットの worktree で行う。

比べる元（`BASES`）は、利用者がいま使っているすべての版のコミットにする。タグや GitHub Releases は、配布に失敗した版にも残るので、それだけでは決めない。

- 実際に配った版を、配布の記録か依頼した人の指示から取る。デスクトップは ADR 0014 の「配布経路」のホストが配っている版、サーバーは動いている版。利用者の版が複数あれば、すべて使う。古い版だけと比べると、間の版で足して出す版で取り消した変更が、差分に出ない。使われている版の一覧に抜けが無いか分からないときは、依頼した人に聞く。
- 取った版のコミットを、`git ls-remote --tags origin` と `gh release list` に照らす（デスクトップのタグの形は ADR 0014 の「リリースと版」。サーバーのタグの形は決まっていない）。食い違えば、理由が分かるまで進めない。
- まだ 1 度も配っていないと確かめられたら、最初のリリースとして空のツリーを使い、全ファイルを範囲にする。配ったかどうか分からないときは、最初のリリースとみなさず、依頼した人に聞く。

手順 1 と 2 のコマンドは、1 つの bash のスクリプトにまとめて実行する。途中の失敗が 0 件に見えないように、先頭の `set` を外さない。

```bash
set -euo pipefail
export LC_ALL=C
OUT=$(mktemp -d); echo "OUT=$OUT"
BASES=(<配った版のコミット> …)   # 最初のリリースなら BASES=("$(git hash-object -t tree /dev/null)")
for b in "${BASES[@]}"; do
  git rev-parse --verify "$b^{tree}" > /dev/null   # 失敗したら git fetch origin <タグかコミット> で取ってやり直す
done
changed() { # どれかの版から変わったファイル
  local b
  for b in "${BASES[@]}"; do git diff --name-only --no-renames "$b" HEAD -- "$@"; done | sort -u
}
changed > "$OUT/range"
wc -l < "$OUT/range"
```

スクリプトが 0 以外で終わったか、範囲が 0 件なら（比べる元の取り違えが疑わしい）、件数を使わず、直してやり直す。直せなければ、7 つのゲートと結論をすべて「確かめられなかった」にする。

`--no-renames` は外さない。外すと、改名したファイルの元のパスが範囲から消える。

## 2. 全ファイルを振り分ける

各ゲートの「パス」を使い、ゲートごとに 1 回ずつ実行する。1 つのファイルが複数のゲートに入ってよい。

```bash
route() { # route <ゲートの記号> <パス...>
  local g="$1" p; shift
  for p in "$@"; do [ -n "$(git ls-files -- "$p")" ] || echo "古いパス: $g $p"; done
  changed "$@" > "$OUT/gate-$g"
  echo "$g: $(wc -l < "$OUT/gate-$g")"
}
route A crates/pelway-db
# …残りのゲートも同じ形で…
touch "$OUT/dismissed-none"
sort -u "$OUT"/gate-* "$OUT"/dismissed-* | comm -23 "$OUT/range" - > "$OUT/residue"
wc -l < "$OUT/residue"
```

「古いパス」が出たら、移った先を探してこのスキルのパスを直す。消えたパスで 0 件になったゲートを、発火しなかったと報告しないためである。

パスの一覧は出発点で、振り分けの根拠はファイルの中身である。範囲の全ファイルについて、すでにどこかのゲートに入ったものも含め、問いに触れるゲートをすべて選び、パスに無くても足す。1 つのゲートに入ったことは、ほかのゲートから外す理由にならない。どのゲートにも触れないファイルは、まとまりごとに理由を付けて `dismissed-<名前>` に書く。理由は「配布物に入らず、ゲートの検査も使っていない」のように、まとまりの全ファイルに当てはまるものにする。ゲートの検査が使う試験・スクリプト・手順書は外さず、そのゲートに入れる。検査を弱める変更が、検査の合格に隠れるためである。

終わりの条件は、`residue` が 0 件になること。0 件にできなければ、残った件数とパスを報告に書き、監査の結論を「確かめられなかった」にする。

## 3. 検査が検出できることを、先に確かめる

何も出ないことを合格とする検査は、使う前に、わざと違反を入れて検出できることを確かめる。問題が無いときも、パスや条件を間違えたときも、同じ「出力なし」になるからである。

1. `git worktree add --detach "$OUT/probe" HEAD` で使い捨ての worktree を作る。
2. その中で、検査が見つけるはずの違反を 1 つ入れる。例: 番号の付いた移行の SQL に 1 行足す。
3. 本番と同じ検査のコマンドをその中で実行し、入れた違反が出ることを確かめる。出なければ検査を直し、直せなければそのゲートを「確かめられなかった」にする。
4. `git worktree remove --force "$OUT/probe"` で消し、元のツリーで検査を実行する。

検査に、違反を検出できることを確かめる試験が付いていて、その試験が今回の実行で通ったときは、それで代えてよい。`scripts/tests/` の試験は `mise exec -- bash scripts/tests/<名前>.test.sh` で動かす。報告に試験の名前を書く。

試験が飛ばされても合格と表示される検査がある。DB の試験は `PELWAY_DATABASE_URL` が無いと飛ぶので、`mise run test:db` で実行する。試験の要約の `skipped` が 0 でなければ、飛んだ試験を調べる。実行できなければ「確かめられなかった」にする。

## 4. ゲート

7 つすべてを扱う。問いに、差分を読んで答える。「確かめ方」のコマンドは答えの一部で、合格しても差分を読むことは省かない。

「確かめ方」の `$BASE` は、`BASES` の版の 1 つを指す。使う検査は `for BASE in "${BASES[@]}"` で版ごとに繰り返し、結果も版ごとに書く。1 つの版でも終えられなければ、そのゲートは「確かめられなかった」にする。

検査のうち前のリリースと比べるものは、最初のリリースでは比べる相手が無い。「比較の対象なし（最初のリリース）」と書き、合格とは書かない。

### A. DB の移行

- パス: `crates/pelway-db`
- 問い: 前のリリースのデータベースに、データを失わずに適用できるか。適用した直後に、前のリリースのコードが動くか。
- 確かめ方:
  - リリース済みの移行が変わっていない（適用済みの移行を変えると、起動時の適用が失敗する）: `git diff --no-renames --name-status --diff-filter=MD "$BASE" -- 'crates/pelway-db/migrations/[0-9]*.sql'` の出力が無い。
  - `cargo nextest run --locked -p pelway-db --test migration_rules` と `mise run test:db` が通る。
  - `crates/pelway-db/MIGRATIONS.md` が、機械検査では分からないのでレビューで確かめるとしている点を、足した移行ごとに読んで確かめる。
  - `BASE` の時点で `migrations/deferred/` にあった移行が、繰り上がっている。逆に、`-- pelway:deferred-promoted` の行を持つ足した移行は、どれも `BASE` の `migrations/deferred/` にあったものである（`git ls-tree -r --name-only "$BASE" -- crates/pelway-db/migrations/deferred/` と中身を比べる）。この行があると `migration_rules` は破壊的な DDL を見逃すので、`BASE` に無かったもの、印の行のほかに中身が違うものは止める。

### B. 契約と保存した値

- パス: `crates/pelway-contract` `crates/pelway-client-core` `crates/pelway-at-rest` `crates/pelway-http` `client/packages/contracts`
- 問い: 前のリリースのクライアントと新しいサーバー、その逆の組で、要求と応答を読めるか。前のリリースが保存した値を読めるか。
- 確かめ方:
  - `mise run contract:typegen-check` が通る。これはサーバーとクライアントの型が同じことだけを示し、前のリリースとの互換は示さない。
  - 変わった型ごとに、項目の追加・削除・改名、列挙の値、`deny_unknown_fields` を読む。
  - 契約の型は、送受信だけでなく保存にも使う（承認カードは JSON のまま DB に入る。`crates/pelway-db/src/approval.rs`）。保存する型が変わったら、`BASE` のコードで書いた値を新しいコードで読む。

### C. 認証とテナントの分離

- パス: `crates/pelway-auth` `crates/pelway-http` `crates/pelway-db` `docs/adr/0005-postgres-row-level-security.md`
- 問い: 配るサーバーは、操作した人を確かめているか。ほかのワークスペースの行を読み書きできないか。
- 確かめ方:
  - 認証の crate が配るものに入っているかを `cargo tree --workspace -e normal -i pelway-auth` で見る。入っていなければ、この crate の試験の合格を、配るサーバーの認証の根拠にしない。
  - `crates/pelway-http/src/lib.rs` で、操作した人の決め方、待ち受けるアドレス、許す Origin を読む。
  - `cargo nextest run --locked -p pelway-auth` が通る。行の分離は、A の `mise run test:db` に含まれる `crates/pelway-db/tests/rls.rs` の結果を使う。

### D. 監査の鎖

- パス: `crates/pelway-audit-checkpoint` `crates/pelway-db/src/admin.rs` `crates/pelway-db/tests/admin_audit.rs` `crates/pelway-db/migrations` `docs/adr/0007-signed-audit-checkpoints.md` `docs/operations/audit-log-shipping.md`
- 問い: 前のリリースが書いた監査の行と署名を、新しいコードで検証できるか。監査の行を消す・書き換える権限が増えていないか。
- 確かめ方:
  - `cargo nextest run --locked -p pelway-audit-checkpoint` が通り、`git diff "$BASE" -- crates/pelway-audit-checkpoint/tests/compat.rs` で固定値が変わっていない。固定値を新しい出力に合わせて直した変更は、合格に見えても止める。
  - 足した移行のうち、権限・ロール・所有者・行の分離（`GRANT`・`REVOKE`・`ROLE`・`OWNER`・`POLICY`・`ROW LEVEL SECURITY`・`DEFAULT PRIVILEGES`）を変える文と、`admin_audit_events` に作用しうるトリガー・ルール・関数を読む。`admin_audit_events` の権限は、A の `mise run test:db` に含まれる `crates/pelway-db/tests/admin_audit.rs` の結果も使う。

### E. 外への送信と実行

- パス: `crates/pelway-mail` `crates/pelway-llm` `crates/pelway-gateway` `crates/pelway-runner` `crates/pelway-schedule` `crates/pelway-http` `crates/pelway-contract/src/ledger.rs` `crates/pelway-contract/src/ledger`
- 問い: 人の承認なしに、または二重に、外へ送る道が増えていないか。外の LLM に渡すデータや送り先が広がっていないか。
- 確かめ方:
  - 上の crate の試験（`cargo nextest run --locked -p <crate>`）と、`crates/pelway-http/tests/real_send.rs` が通る。
  - 送信を呼ぶ箇所と、送り先・鍵・データの扱いの既定値の差分を読む。

### F. デスクトップ

- パス: `client` `crates/pelway-client-ui` `docs/design-system/tokens` `docs/adr/0014-desktop-client-electron.md`
- 問い: 画面と本体の境界が弱まっていないか。前の版が端末に残したものを、新しい版が読めるか。更新で前の版から移れるか。
- 確かめ方:
  - `mise run client:verify` が通る。
  - ADR 0014 の「Electron のセキュリティの既定」と `client/apps/desktop/src/main` を突き合わせる。
  - 端末に書く場所を `rg -n 'localStorage|indexedDB|safeStorage|userData|writeFile' client/apps client/packages` で探し、増えたものと形の変わったものを読む。

### G. 依存と検査

- パス: `Cargo.toml` `Cargo.lock` `client/bun.lock` `client/package.json` `.cargo` `deny.toml` `deny-warn.toml` `osv-scanner.toml` `.semgrepignore` `.gitleaks.toml` `.gitattributes` `clippy.toml` `hk.pkl` `mise.toml` `mise.lock` `mise.security.toml` `mise.security.lock` `.mise` `.config` `.github` `scripts` `.agents/skills/audit-release`
- 問い: 公開済みの脆弱性がある依存を配らないか。ほかのゲートが頼る検査が弱まっていないか。
- 確かめ方:
  - `mise run deny-check` と `mise run actions-lock-check` が通る。`client/bun.lock` の依存は、`client` で `mise exec -- bun audit` を実行し、exit 0 であることを確かめる（security-scan の依存の検査は `Cargo.lock` だけを読む）。
  - 除外・無視・許可の一覧と、必須チェックの条件が増えた箇所を読み、理由を確かめる。

## 5. 報告する

7 行すべてを書く。状態は次の 3 つから選ぶ。

- **発火した**: 範囲に 1 件以上あり、確かめ方をすべて終え、古いパスも残っていない。結果に「問題なし」か、見つけた問題を書く。
- **発火しなかった**: 範囲に 0 件で、パスが古くないことも確かめた。
- **確かめられなかった**: 件数が分からない、古いパスの移った先が分からない、または終えられなかった確かめ方が 1 つでもある。0 件でもこの状態になる。理由と、確かめるのに要るものを書く。

```markdown
監査: <製品> <BASES のすべての版か「最初のリリース」>..<HEAD の 40 桁>
範囲: <件数> 件 = ゲートに入れた <件数> 件（重複を除く）+ 外した <件数> 件 + 残り <件数> 件

| ゲート | 状態 | 件数 | 確かめたコマンドと結果 | 検出の確認 | 結果 |
|---|---|---|---|---|---|
| A. DB の移行 | | | | <入れた違反と出力、試験の名前、または「不要（理由）」> | |

外したまとまり: <まとまり>（<件数> 件、理由）
結論: <出せる | 止める | 確かめられなかった>
```

結論は、見つけた問題が 1 つでもあれば「止める」、問題は無いが「確かめられなかった」のゲートか残りがあれば「確かめられなかった」、どちらも無ければ「出せる」とする。「比較の対象なし（最初のリリース）」だけでは「確かめられなかった」にしない。

公開する前に直さないと危ない弱点は、報告や Issue に書かず、hatai に直接知らせる（`AGENTS.md`「Separate Issues」）。
