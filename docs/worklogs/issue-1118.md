# Issue #1118 の作業ログ

## 直したファイル

- `.agents/skills/command-team/references/merge.md`: 投入後の照合を「マージ後の照合」として書き直し、ケース A で残す記録に投入コメントの ID を足した。チェックボックスで投入した旨のコメントを求める文は外した
- `.agents/skills/command-team/SKILL.md`: 「止まる条件」の表の、マージ後の照合の行に、hatai 本人の投入で巡回記録に残すものを除くことを足した
- `docs/agents/grokbot-runbook.md`: 上の決まりと食い違う要約 2 か所
- `docs/superpowers/specs/agent-team.md`: マージ後の照合の要約
- `scripts/tests/board-patrol-docs.test.sh`: 条件 6d の古い文の pin 2 件を、新しい照合の各段（投入者・head・投入の一意性・Approve・必須チェック・QA 合格・hatai の投入の報告）の文の pin に替えた

## 実例での確認

- PR #1103: `Submitted by` の時刻は 2026-12-21 03:09:07 UTC、マージされた head `8091cd435` の最初の `verify` の実行は同日 08:10:20 UTC、マージは 08:19:01 UTC。投入の後に push された head が、投入し直した記録の無いままマージされている
- PR #1353: 投入は 2026-12-23 10:50:47 UTC、`mise run verify` の完了は 10:54:24 UTC、マージは 10:59:17 UTC。必須チェックの完了は投入より後で、マージより前である
- 最近マージされた PR のうち確かめた 30 件の `Submitted by` は、すべて `@hatai` だった

- PR #1103: ブランチの更新履歴（`activity`）では、投入時刻の時点の head は `f2c189a03`、マージされた head `8091cd435` の push は 2026-12-21 08:10:14 UTC。投入の後に head が動いたことを読める
- PR #1353: 同じ履歴で、最後の更新は投入より前の 2026-12-22 15:08:43 UTC、`after` はマージされた head `a6c27bcc7`。どちらのブランチも、削除の後に読めた
- PR #1103・#1346・#1353: `trunk-io[bot]` のコメントの編集履歴（GraphQL の `userContentEdits`）は 6 件ずつで、編集者はすべて `trunk-io`（`Bot`）だった
- PR #891・#1197: `pelway-dev[bot]` の `/trunk merge` の後にマージされた。`trunk-io[bot]` のコメントは `Merged successfully` だけで、`Submitted by` の行は無い
- PR #1353（マージ後）・#1365（open の状態）: `pulls?state=all&head=hatai:<ブランチ>` が返す PR はどちらも 1 件だった
- 直近のマージ済み PR 30 件: `pelway-dev[bot]` のコメント 120 件と `pelway-review[bot]` のレビューに、編集されたものは無かった。コメントの削除があったのは #1343 だけで、hatai が `pelway-dev[bot]` のコメント 2 件を消したことを `COMMENT_DELETED_EVENT` で読めた
- 直近に更新されたマージ済み PR 30 件（GraphQL の `lastEditedAt`）: `hatai` のコメント 34 件とレビュー 21 件、`pelway-qa[bot]` のコメント 4 件、`pelway-dev[bot]` のコメント 120 件、`pelway-review[bot]` のレビュー 42 件に、編集されたものは無かった
- `Pelway` の新しい PR から読んだコメント 922 件のうち、編集されたもの 213 件: すべてで `lastEditedAt` に値があり、`created_at` と `updated_at` も違っていた。作成と同じ秒の編集は無かった
- 作成と同じ秒の編集で `lastEditedAt` に値が入る実例: https://github.com/vercel/ai/pull/26359#issuecomment-7949133927 （`createdAt`・`lastEditedAt`・`userContentEdits` の `editedAt` がどれも 2026-12-22 11:33:59 UTC、`updatedAt` は 11:34:00 UTC）。公開リポジトリの編集されたコメントを読んで見つけた 1 件
- 公開リポジトリのコメントには、`updated_at` だけが進み `lastEditedAt` が空のものがある（調べた 598 件のうち 42 件。22 件は最小化されていて、20 件は理由を確かめられていない）。このため、REST の時刻の差も編集の条件に残した
- `verify` の run `50246574704` の試行 2: やり直さなかった `pr-size` が、元の完了時刻（試行 2 の開始より前）の `success` のまま `/jobs` に載っている。run `50407359711` の試行 2 には、前の試行で完了した `mise run verify` の `success` が同じように載っている

## Issue の受け入れ条件から変えた点

- 受け入れ条件は、hatai 側の証跡を「マージされた head に結び付いた未編集のコメントだけ」に限っている。hatai の決定（https://github.com/hatai/Pelway/issues/1118#issuecomment-8017299286 ）により、編集履歴を確かめた Trunk のコメントで投入者を特定し、本人の投入で条件が欠けていたものは手順違反にせず巡回記録に残す形にした

## 失敗の筋（最終）

- 失敗の筋: 同じ SHA で投入をやり直したとき、受理されなかった古い投入の記録や、前の head への投入が、マージの裏付けに数えられる
  対応: マージされた head が PR に来てから投入時刻までの `/trunk merge` コメントがちょうど 1 件で、その ID が巡回記録にあることを求める。2 件以上、編集されたコメント、コメントの削除があれば報告する。投入時の head はブランチの更新履歴で確かめる
  確かめ方: skill の「マージ後の照合」の 1・2 の通読
- 失敗の筋: マージの後に届いた Approve・QA 合格・チェックの成功を数え、マージ時に条件が欠けていたことを見逃す。マージ前に dismiss されたレビューを有効と数える
  対応: 投入時刻とマージ時刻のそれぞれの状態を、その時刻までの記録だけで組み立て直す。dismiss は timeline でレビューごとに対応させ、必須チェックは対象 PR の最新の試行だけを見る。投入やマージと同じ秒の記録で前後が判定を左右するときは報告する
  確かめ方: 同上の 3 の通読
- 失敗の筋: PR に残った hatai の古いコメントや、書き換えられた Trunk のコメントによって、別の名義の投入が hatai の投入に数えられる
  対応: hatai のコメントは裏付けに使わず、Trunk のコメントの `Submitted by` を使う。編集履歴の編集者が `trunk-io` と `hatai` だけのときに限って数え、投入時の head がマージされた head であることをブランチの更新履歴で確かめる
  確かめ方: 同上の 2 の通読
- 失敗の筋: 別の PR や前の head で検査を通した SHA が、hatai の投入の後に push されてマージされ、報告されない
  対応: `verify` の実行の時刻を head の証拠に使わず、ブランチの更新履歴で投入時の head を確かめる。投入の後に head が動いていれば、投入者によらず報告する
  確かめ方: 同上の 2 の通読
- 失敗の筋: 同じブランチと SHA で PR を作り直したとき、前の PR のチェックの成功が、対象 PR の証跡に数えられる
  対応: そのブランチの PR が対象 PR の 1 件だけのときに限って実行を数え、2 件以上なら照合不能として報告する
  確かめ方: 同上の 3 の通読
- 失敗の筋: 未解消の `[review-invalid]` や round 4 のラウンドサマリーが編集・削除され、無効な Approve や admin マージの対象が無かった状態に組み立て直される
  対応: 条件が欠けたことを示す記録は編集を理由に捨てない。判定に使う記録を残す名義（`pelway-dev[bot]`・`pelway-review[bot]`・`pelway-qa[bot]`・`hatai`）のコメントとレビューの編集、PR のコメントの削除は、作られた時期によらず報告する
  確かめ方: 同上の冒頭と 3 の「記録の書き換え」の通読
- 失敗の筋: 投入の時点で有効だった QA 合格や `[review-invalid-resolved]` が後から編集され、未編集の条件で候補から外れる。hatai 本人の投入では「条件が欠けていた」と巡回記録に残るだけで、当時の状態を確かめられないことが報告されない
  対応: 上の 4 名義のコメントとレビューの編集を、書式や未編集の条件で候補を絞る前に全件確かめ、あれば hatai 本人の投入でも報告する
  確かめ方: 同上。報告に回す条件の文があることは `scripts/tests/board-patrol-docs.test.sh` の条件 6d で確かめる
- 失敗の筋: 判定に使うコメントが作成と同じ秒に編集され、REST の時刻の差に出ないため、未編集と数えられて報告されない
  対応: 編集の有無を GraphQL の `lastEditedAt` で確かめ、REST の時刻の差でも編集とみなす。`lastEditedAt` を読めなければ確かめられないものとして報告する
  確かめ方: 同上の冒頭の定義と、2 のケース A・3 の「記録の書き換え」の通読。文があることは条件 6d で確かめる
- 失敗の筋: 照合に使う値を読めないときに、条件を満たしたと扱う
  対応: 確かめられないものと対応を決められないものは hatai に報告する
  確かめ方: 同上の冒頭の通読

## 未確認の項目

- `Submitted by` が載る書式での、`pelway-dev[bot]` の login の表記と、`/trunk merge` コメントの作成時刻との差
- `pelway-dev[bot]` が自分のコメントを消したときに `COMMENT_DELETED_EVENT` が残るか
- この手順で dismiss されたレビューを含む PR を照合した実例
- 作成と同じ秒の編集で、`updated_at` も `created_at` と同じになる実例（見つけた 1 件では、`updated_at` が 1 秒進んでいた）
