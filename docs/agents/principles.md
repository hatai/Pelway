# 原則インデックス

運用原則の索引。各原則は why（なぜ）と正本への参照だけを持ち、規則の本文は正本にだけ置く。この索引と正本が食い違う場合は、正本が優先する。

## 強制の種別

- **ゲート**: コード・CI・helper が強制する。守りはゲート側にあり、この索引の文は案内である
- **規律**: エージェントの判断規律。ゲートはないので、原則があること自体を安全の根拠にしない

## 原則

| slug | why | 正本 | 種別 |
|---|---|---|---|
| `review-until-clean` | 回数の上限で止めると must-fix が残ったまま人間に戻り、レビューの往復が滞留する。回数と権限の境界は別の問題として分けて扱う | `docs/agents/decisions.md` の `t629u`、skill `command-team` の「レビューのラウンド」 | 規律 |
| `pr-size-stop` | 大きい差分はレビュー可能性と問題の切り分けを落とす。例外を常態化させるより、止まって分割案を書くほうが安全 | `docs/agents/decisions.md` の `issue-806`、skill `implement-issue` の止まる条件 | ゲート＋規律 |
| `quota-failure-not-streak` | 利用上限はコードの問題ではない。失敗として数えると正常な PR が停滞扱いになり、手で再開を予約すると head のずれを見逃す | skill `implement-issue` の「輸入スキル」 | 規律 |
| `prior-art-first` | 先行方式の比較なしに新しい方式を作ると、既存の守りや運用の知見を取りこぼす。方式の選択は影響範囲が広いので人間の判断に残す | `AGENTS.md` の「Prior art first」（hard rule） | 規律（hard rule の案内） |
| `conductor-no-close` | クローズと取り消しは元に戻しにくい操作。指揮役の権限を「前に進めること」に限ることで、誤った終了を防ぐ | `docs/agents/grokbot-runbook.md` の「しないこと」、`docs/agents/human-actions.md` の H19・H26 | 規律 |
| `externalize-decisions` | 指揮役は圧縮と交代を前提に動くため、セッションの文脈の中だけにある判断は失われる。先に記録を残すことが、結果不明の操作の照合の土台にもなる | `docs/agents/conductor-context.md` の「操作発行時の記録（常時ルール）」「圧縮前の外部化チェック」 | 規律 |
| `unknown-result-no-retry` | 結果が分からないまま再実行すると、二重のコメント・二重のスレッド起動・マージの競合といった二重実行の事故になる | `docs/agents/conductor-context.md` の「結果不明の操作の照合」 | 規律 |
| `restore-from-source` | 圧縮や交代のあとの記憶は欠けていることがある。正本からの再構成だけが、前提と実状態の食い違いを検出できる | `docs/agents/conductor-context.md` の「復元検証」 | 規律 |

## 暫定ルール

- poteto-mode の開始手順の様式と Pelway の止まる条件（各 skill の止まる条件。索引は `docs/agents/invariants.md` の「止まる条件と fail-closed」）が食い違うときは、Pelway の止まる条件が全面的に優先する

## 原則にしないもの

- ゲートそのもの（例: verify の印と push ゲート）。原則文にすると迂回条件が手順書へ複製される
- `docs/agents/human-actions.md` の未決の提案行。人間の承認の記録形式は、検査側（Issue #602）に置く
- 環境の事実。検証日付つきで `docs/dev-environment.md` に置く
- 手順そのもの。runbook と `docs/agents/conductor-context.md` に置く
- slug に H 番号・Issue 番号などの識別子を使わない（番号は表の都合で変わるため）
