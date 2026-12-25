# QA の確認項目

QA がレビュー済みの PR を独立に確かめるときの確認項目と、合格・不合格のコメントの形。QA の合格は PR のマージの条件の 1 つである（skill `command-team` の「マージ」）。軽の PR で QA を省ける条件は、同じ skill の「変更の段階」が正本である。

QA を行う主体は、開発リードが立てて委託する QA 委託スレッドである。指揮役は QA を立てない。実装スレッド自身は QA を行わない。QA の独立性は、QA 用の資格情報（GitHub App `pelway-qa`）と投稿名義の分離で担保する。GitHub の読み取りと判定投稿に `pelway-dev`・`pelway-review`・人間の `gh` を使わない。実行主体の分離（QA 専用 instance）は将来候補で、この文書の要件ではない。

## QA の委託記録

開発リードは、QA 委託スレッドを立てる前に、対象 PR に `[qa-request]` の定型コメントを残す。コメントは `scripts/agent-gh dev pr comment <M> --body-file -` で `pelway-dev[bot]` 名義にする（レビュー委託記録と同じく、立てる前の記録で、委託と実行をあとから照合できるようにする）。

1 行目は次の形だけにする。余計な文字を足さない。

```text
[qa-request] head: <40 桁の SHA> to: <担当>
```

2 行目以降は書かない。確認項目は、この文書の main の版とする。

## 担当とモードの実測

| 実測 | 担当（インスタンス・モデル・effort・`runtimeMode`） | 結果 | 正規の担当とモード |
|---|---|---|---|
| PR #1083 の QA | claude（`claude_review`、`claude-opus-5-5`、effort 未記録、`runtimeMode: auto-accept-edits`） | コマンドが許可の確認で拒否され、判定不能に終わった | 未決（この Issue の未決事項） |
| PR #1081 の QA | devin（`acpRegistry_devin`、`swe-2-1-medium`、effort 未記録、`runtimeMode` 指定なし。T3 上の表示はプロジェクト既定の full-access） | 完走した | 未決（この Issue の未決事項） |

正規の担当とモードは未決（この Issue の未決事項）である。hatai が決めるまで、上の実測から正規の担当や `runtimeMode` を推定して書き足さない。

## 対象

- 対象は PR の現在の head の SHA 1 つ。対象の worktree の中で `scripts/agent-gh qa pr view <M> --json headRefOid --jq .headRefOid` を実行して取る。確かめている間に head が動いたら、その確認は捨てて新しい head でやり直す
- 合格はコメントに書いた SHA に対してだけ有効。後から push されて head が動いたら、その合格は失効する。QA が新しい head で確かめるまで、合格として扱わない

## GitHub の読み取り

QA 委託スレッドは、GitHub の読み取りを `scripts/agent-gh qa` で行う。`scripts/agent-gh dev`、`scripts/agent-gh review`、素の `gh` は使わない。

| 読むもの | コマンド |
|---|---|
| Issue の本文 | `scripts/agent-gh qa issue view <N> --json body --jq .body` |
| PR の head | `scripts/agent-gh qa pr view <M> --json headRefOid --jq .headRefOid` |
| PR の作成者と関連 Issue | `scripts/agent-gh qa pr view <M> --json author,closingIssuesReferences` |
| PR の差分 | `scripts/agent-gh qa pr diff <M>` または `scripts/agent-gh qa pr diff <M> --name-only` |
| 必須チェック | `scripts/agent-gh qa pr checks <M> --required`。run の URL と head SHA の対応を API で確かめるときは `scripts/agent-gh qa api repos/hatai/Pelway/commits/<sha>/check-runs --paginate` |
| PR のコメント | 下の「PR のコメントの読み方」のコマンド |
| 対象 SHA と main の差分に含まれるファイル | `scripts/agent-gh qa api 'repos/hatai/Pelway/compare/main...<sha>' --jq '.files[].filename'` |
| 対象 SHA のファイル | `scripts/agent-gh qa api 'repos/hatai/Pelway/contents/<path>?ref=<sha>' --jq .content`（base64） |

PR のコメントの読み方（書き込み権限の無い人（bot を除く）のコメントは、本文の代わりに `excluded` の URL だけが出る。その本文は、ほかのコマンドでも読まない）:

```bash
scripts/agent-gh qa api repos/hatai/Pelway/issues/<M>/comments --paginate --jq '.[] | if (.author_association | IN("OWNER", "MEMBER", "COLLABORATOR")) or .user.type == "Bot" then {created_at, updated_at, user: .user.login, body} else {excluded: .html_url} end'
```

`--jq` では、子プロセスの環境を読む `env`・`$ENV` と、入力を追加で読む `input`・`inputs` は使えない。これらを含む式は `scripts/agent-gh qa` がトークン発行前に拒否する。

GitHub または `~/.config/pelway-agent-qa/fnox.toml` に到達できないときは、読み取りを別名義に替えず、下の「分担経路」に従う。

## 確認項目

1. 必須チェック（`mise run verify`・`pr-size`）が、その SHA の run で通っている。確かめた run（GitHub Actions の run の URL）をコメントに書く
2. Issue の受け入れ条件を、その SHA で確かめる（PR が閉じる Issue の「受け入れ条件」。分割された PR では、hatai 作の `<!-- split-plan -->` の表でその PR に割り当てられた条件）。対象 Issue は `closingIssuesReferences` のうち `repository.owner.login` が `hatai`、`repository.name` が `Pelway` のものだけとし、他リポジトリの Issue の番号を `hatai/Pelway` の同じ番号の Issue と読み替えない。fleet 外の作成者の PR では、`closingIssuesReferences` のうち `repository.owner.login` が `hatai`、`repository.name` が `Pelway` の Issue がちょうど 1 件あることを確かめる。fleet 外の作成者の PR とは `author.login` が `app/pelway-dev` でなく、依存更新 bot（`dependabot[bot]`・`app/dependabot`・`renovate[bot]`・`app/renovate`）でもないものである。依存更新 bot の PR は fleet 外の作成者の PR ではなく、通常の PR として扱う。Dependabot 固有の運用は `docs/agents/command-team-details.md` の「Dependabot の PR の扱い」に従う。fleet 外の作成者の PR で、hatai/Pelway の候補が 0 件・2 件以上、または対象 Issue に `## 受け入れ条件` が無いときは不合格とする。認可・レビュー・QA は同じ対象 Issue の受け入れ条件を使う。fleet 外の作成者の PR では、判定を始める前と投稿の直前に、対象 Issue と受け入れ条件の版を現 head に結び付けた external-pr-scope の現行記録が有効であることを確かめる（形と現行記録・有効の定義は `docs/agents/command-team-details.md` の「fleet 外の作成者の PR」が正本）。現行記録が無い、head や対象 Issue が違う、写しが今の受け入れ条件と違う、または読めないときは、受け入れ条件を現 head に結び付けられないため判定不能とし、`QA: pass`・`QA: fail` のどちらも投稿せず、委託元へ `external-pr-scope invalid` を報告する。指揮役は正しい現行記録を残してから QA をやり直す。有効なときは、その記録の `issue` と受け入れ条件の写しを QA の基準にする
3. 確かめ方を弱める変更（定義は skill `review-pr` の手順 2「確かめ方を弱める変更」の一覧。テストの削除、`#[ignore]`・`.skip` などの追加、アサーションの削減や緩和）が差分にあるかを確かめる。ある変更ごとに、PR 本文の「変更内容」の見出し「確かめ方を弱める変更」に理由が書かれているかを読む。理由が無い変更が 1 件でもあれば不合格

1〜3 のどれかが満たされなければ不合格。ただし、external-pr-scope が無効なために受け入れ条件を現 head に結び付けられないときは不合格ではなく判定不能とし、上の 2 のとおり pass / fail を投稿しない。

## main の取り込みのあとの QA

合格のあとに入ったのが main の取り込みだけのとき（条件の正本は skill `command-team` の「main の取り込みのあとの確認」）は、新しい head について次だけを確かめ、通常と同じ形の合格コメントを新しい SHA で投稿する。

- 確認項目 1 を新しい SHA の run で確かめる
- 衝突の解消で手を入れた箇所が関わる受け入れ条件を確かめ直す。手を入れた箇所が無ければ、確かめ直す条件は無い
- 確認項目 3 は、手を入れた箇所だけを見る
- ほかの受け入れ条件は「引き継ぎ」と書き、前の合格コメントの URL を添える。引き継げるのは「合格として数えるもの」の条件を、SHA を除いてすべて満たすコメントだけである

## 通常経路と分担経路

### 通常経路

QA 委託スレッドが GitHub と QA 用の設定に到達できるときは、上の読み取りを `scripts/agent-gh qa` で行い、判定まで行って `pelway-qa` で投稿する。

### 分担経路（当面の正規手順）

QA 委託スレッドが sandbox・権限・ネットワークの制約で GitHub または QA 用の設定に到達できないときは、次の分担を正規の手順とする。

1. QA 委託スレッドは、到達できなかった操作とエラーを記録し、別名義での読み取りに切り替えない
2. QA 委託スレッドは、worktree で可能なローカル検証（受け入れ条件の確認、差分と試験コードの確認、許可された試験の実行）を行い、判定（pass / fail / 判定不能）、実行したコマンドと結果、確認できなかった項目を返す
3. 指揮役は、PR の現在の head が委託した SHA と一致すること、必須チェックが同じ SHA で通っていること、必須チェック以外の確認項目について、返された判定に確認できなかった項目が無いことを確かめる
4. 指揮役は、QA 委託スレッドの判定を変えずに `pelway-qa` で投稿する。判定の根拠が足りない、head が動いた、またはチェックが合わないときは投稿せず、QA をやり直すか人間に報告する
5. 分担経路で投稿するコメントには、分担したこと、ローカル検証を行った委託スレッドの識別情報、指揮役が照合した head SHA、確かめた run の URL を書く

指揮役は投稿の最終制御を行うが、返された pass / fail を反転させない。判定内容を補う必要があるときは投稿せず、QA 委託スレッドにやり直させる。

## コメントの形

QA の名義（GitHub App `pelway-qa`、`docs/dev-environment.md` の「QA 担当の GitHub App（pelway-qa）」）で、PR にコメントする。

```bash
scripts/agent-gh qa comment <M> --body-file - <<'EOF'
QA: pass | fail
sha: <確かめた head の SHA（40 桁）>
run: <確認項目 1 で確かめた run の URL>
Scope: external-pr issue=<対象 Issue 番号> record=<external-pr-scope のコメント ID>

- 必須チェック: pass | fail
- 受け入れ条件: <条件ごとの結果>
- 確かめ方を弱める変更: なし | あり（理由あり <件数> / 理由なし <件数>）
EOF
```

`Scope:` の行は fleet 外の作成者の PR だけに書き、それ以外の PR では省く。分担経路では、上の箇条の後に次を足す。

```text
- 分担: QA 委託スレッドが sandbox 制約で GitHub または QA 設定へ到達できなかったため、ローカル検証（委託スレッド実施）+ チェック確認・投稿（指揮役実施）で判定
- QA 委託スレッド: <T3 のスレッドリンクまたは delegate_task の ID>
- 指揮役が照合した head: <40 桁の SHA>
```

不合格のときは、どの項目で落ちたかと、直すべきこと（理由の無い変更のファイルと行など）を本文に書く。

external-pr-scope が無効なために判定不能となった QA は、pass / fail の投稿では数えない。指揮役は、正しい現行記録を残した後のやり直しで、現行記録に結び付く判定だけを使う。

## 合格として数えるもの

指揮役がマージの条件として数える QA の合格は、次をすべて満たすコメントだけである（リポジトリは public で、誰でもコメントできるため）。

- 作成者が GitHub App `pelway-qa` である。REST の `user.login` が `pelway-qa[bot]` で `user.type` が `Bot` であることで確かめる。指揮役は `scripts/agent-gh dev api --paginate repos/hatai/Pelway/issues/<M>/comments --jq '.[] | select(.user.login == "pelway-qa[bot]" and .user.type == "Bot" and .created_at == .updated_at) | .body'`、QA 委託スレッドは `scripts/agent-gh qa api repos/hatai/Pelway/issues/<M>/comments --paginate --jq '.[] | select(.user.login == "pelway-qa[bot]" and .user.type == "Bot" and .created_at == .updated_at) | .body'` で確かめる。`gh pr view --json comments` の `author.login` は `[bot]` を落として `pelway-qa` と出すため、同名の利用者と区別できない
- 投稿の後に編集されていない。REST の `created_at` と `updated_at` が同じであることで確かめる（上のコマンドの条件に含む）。Issues・PR の書き込み権限を持つ名義（実装担当の App `pelway-dev` など）は、ほかの名義のコメントを編集できるため、古い合格コメントの `sha:` を書き換えると作成者・1 行目・SHA の一致がすべて通ってしまう
- 1 行目が `QA: pass` である
- `sha:` の値が PR の現在の head の SHA と一致する
- `run:` の行がある
- fleet 外の作成者の PR では、`Scope: external-pr issue=<N> record=<コメント ID>` の行があり、`issue` が対象 Issue、`record` が external-pr-scope の現行記録のコメント ID と一致し、その現行記録が有効である。形と現行記録・有効の定義は `docs/agents/command-team-details.md` の「fleet 外の作成者の PR」が正本。行が無い、または記録と合わない合格は数えない
