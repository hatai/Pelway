# Skill helpers: スキル同梱のヘルパーとテストの規約

スキルの本文(`SKILL.md`)は判断と手順の指示を書く場所で、検証可能な部分は実行可能なヘルパーとそのテストとして `SKILL.md` と同じディレクトリに同梱できる。機械な手順がヘルパーに落ちたらテストを付けて同梱し、スキルの振る舞いをテストで守る。

- 原型: elie222/rakazo の `.agents/skills/pr-watch`（pr-digest とそのテスト）と `.agents/skills/translate`（catalog-gaps とそのテスト）
- Pelway での実例: `.agents/skills/pr-watch/pr-digest`（#217）、`.agents/skills/review-pr/high-risk-triggers`、`.agents/skills/write-issue/check-issue-body`、`.agents/skills/implement-issue/check-memo`（各同梱 `*.test.sh` 付き）

## 同梱できるものの範囲

- スキルの手順のうち機械な部分（集計、検査、変換、整形、条件待ち）をヘルパーに落とせる。落ちたものは同梱する。`SKILL.md` には判断（何を選ぶか、何を迷うか）とヘルパーの呼び出し方を書き、ヘルパーが計算・変換の中身を担う。
- 文章でしか書けない判断（コードの良し悪し、指摘の重み）は無理にコード化しない。
- 同梱は skills-lock.json が管理しないローカル管理のスキルに限る。skills-lock.json が外部リポジトリ（actionbook/rust-skills 等）からハッシュで固定するスキルには足せない（更新時に上書きされて消える）。
- ヘルパーは bash スクリプト（`#!/usr/bin/env bash`、拡張子なし、実行可能ビット付き）。名前は動作を言う短い kebab-case 英語（pr-digest、catalog-gaps）。依存は bash と POSIX の標準コマンド（grep、sed、awk、sort、comm、cut、head、tail など）、git、jq、scripts/agent-gh の範囲に限り、追加のランタイムやパッケージ（node、python、追加の cargo ツールなど）を持ち込まない。
- AI 開発チームの役割として動くエージェントがヘルパーから行う GitHub との通信は `scripts/agent-gh dev` 経由（AGENTS.md の決まりと同じ）。人間の共同開発者と外部 sandbox のエージェントは、自分たちの明示した名義の経路を使う。

## テストの置き場と実行方法

- テストはヘルパーと同じディレクトリに `<ヘルパー名>.test.sh` として置く（pr-digest なら pr-digest.test.sh）。
- テストの形式は `scripts/tests/*.test.sh` と同じ: `set -uo pipefail`、`mktemp -d` の一時ディレクトリの中で閉じて動く、外部コマンド（gh、agent-gh）はモックに差し替える、失敗を配列に溜めて最後に一括報告し、1 つでもあれば非 0 で終わる。
- 実行は `mise run script-test`。`scripts/tests/*.test.sh` と `.agents/skills/<name>/*.test.sh` は script-test が自動収集する（収集の実体は `scripts/script-test.sh`）。ヘルパーを同梱したら test.sh をヘルパーと同じディレクトリに置くだけでよく、mise.toml の編集は不要。`mise run verify`（verify-test）と CI で走る。
- 数十秒かかる動作の検査と、文書やスキルの文言の検査は、別の `*.test.sh` に分ける。`scripts/verify-plan.ts` はファイル単位でテストを選び、テスト本文に書かれたパスも選択の条件にするため、同じファイルに置くと文書だけの変更でも動作の検査が走る（分けた例: `conductor-watch-ensure.test.sh` と `conductor-watch-ensure-docs.test.sh`）。
- `scripts/shellcheck.sh`（`mise run shellcheck`）の対象は現行 `scripts/` 配下のみ（既存のスキル側スクリプトに警告が残っており、`scripts/tests/shellcheck.test.sh` も `scripts/` 件数一致を検査するため）。スキル同梱のヘルパーとテストを追加・編集したときは、`shellcheck --severity=warning --exclude=SC2337 .agents/skills/<name>/<helper> .agents/skills/<name>/<helper>.test.sh` を直接実行して指摘 0 件を確かめる。

## 両側ツリーでの同梱物の扱い

- 実体は `.agents/skills/<name>/` だけに置く。`.claude/skills/<name>` はディレクトリごとのシンボリックリンクなので、ヘルパーもテストも両側から同じ物が見える。
- スキルに変更を入れたら `diff -r .claude/skills/<name> .agents/skills/<name>` が空であることを確かめる（AGENTS.md の決まりと同じ）。
- ヘルパーとテストの行数は pr-size に数える。`.agents/skills/**` は .gitattributes で linguist-generated が付くため、ヘルパーを同梱するスキルは `.gitattributes` の `-linguist-generated` 列挙に入れて行数を可視化する（pr-watch がこの形）。

## 同梱の候補（機械な手順を持つ既存スキル）

| スキル | 機械な手順 | ヘルパーの案 |
|---|---|---|
| command-team | 振り分け: pr-size の行数・変更パス・ラベル・修正回数からモデルと effort を決める表の適用。高リスク判定（skill `command-team` の「レビュー担当と effort」の表の高リスクの条件）。Codex の見落とし率の集計 | 行数・パス・ラベルから振り分け行と高リスク判定を返す |
| write-pull-request | 「事実を集める」: verify の出力、pr-size の行数、コミット一覧の整形 | 差分とコマンド出力から PR 本文の材料を整形 |

各候補の実装は候補ごとに別 Issue で行う。この表は候補であって作業計画ではない。
