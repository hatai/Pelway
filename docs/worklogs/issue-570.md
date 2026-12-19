# Issue #570 の作業ログ

Issue #570 は調査 Issue で、成果物は調査報告 `docs/research/sandbox-host-exec-paths.md` と `docs/research/README.md` の行（PR #979）。調査は skill `investigate-bug`、PR #979 のレビューへの修正は skill `implement-issue` の手順に従った。この作業ログは round 2 で作った（round 1 までの分はさかのぼって記録し、箇所は PR 本文とラウンドサマリー `### review round 1` による）。公開版と同じく、調査対象の具体的な箇所・経路・条件と確認の方法は書かない（`docs/agents/human-actions.md` の H38）。

## 失敗の筋（実装前）

- 失敗の筋: 報告書が、main に無い文書を参照して読めない。
  確かめ方: `grep -o -E 'docs/[A-Za-z0-9_./-]+\.md' docs/research/sandbox-host-exec-paths.md | sort -u` の各パスが `ls` で存在すること
- 失敗の筋: README の表の行が、表の前提（測定報告・実機検証）と違う種類の文書を指す。
  確かめ方: `grep -n 'sandbox-host-exec-paths' docs/research/README.md` が「測定報告（実機検証）」の表の行であること

## 失敗の筋（round 1 の最終）

- 失敗の筋: 公開版（報告書・README の行・PR 本文）に、未修正の境界回避の手がかりになる具体的な記述が残る。
  確かめ方: PR #979 のラウンドサマリー `### review round 1` のとおり、公開版 3 箇所を読んで、調査対象の具体的な箇所・経路・条件・手順が無いことを確認する
- 失敗の筋: 公開版を概要に絞ったことで、観測と推定の区別が落ち、結論や頻度が証拠の範囲を超える。
  確かめ方: 報告書の「結論」と「報告の読み取り」の頻度の行に、観測・推定・未検証の別が書いてあること
- 上の「報告書が、main に無い文書を参照して読めない」「README の表の行が表の前提と違う種類の文書を指す」の 2 件は round 1 でも残る（確かめ方は実装前と同じ）

## 失敗の筋（round 2 の最終）

- 失敗の筋: 公開版（報告書・README の行・PR 本文・この作業ログ）に、未対処の問題を試す手がかりになる具体的な記述が残る。
  確かめ方: 報告書のインラインコードの一覧（``grep -o '`[^`]*`' docs/research/sandbox-host-exec-paths.md | sort -u``）が、版の sha・ラベル名・文書のパス・skill 名だけであること。PR 本文とこの作業ログを読んで、調査対象の箇所・経路・条件・確認の方法が無いこと
- 失敗の筋: 報告書の「頻度」が、確認した範囲を超えた断言になる（個々の計測で同じ範囲を確認したように読える）。
  確かめ方: `grep -n '毎回' docs/research/sandbox-host-exec-paths.md` が 0 行で、「報告の読み取り」の頻度の行に「計測した範囲で確認できた」とあること
- 失敗の筋: 報告書の「結論」が、観測・推定・未確認の区別を失う。
  確かめ方: 「結論」に観点ごとの表があり、確度の列に観測・推定・未確認が書いてあること
- 失敗の筋: 作業ログが無いため、review-pr 手順 2 の条件（実装前と最終の「失敗の筋」の記録）を満たせない。
  確かめ方: このファイルに `## 失敗の筋（実装前）` と `## 失敗の筋（round 2 の最終）` と `## 実装者メモ（round 2）` があること（`grep -n -E '^## ' docs/worklogs/issue-570.md`）
- 失敗の筋: PR 本文の履歴に関する記述が、決定済みの取り込み方式（squash マージ）を明記せず、前の版の扱いが未決のように読える。
  確かめ方: PR 本文の「リスクとセキュリティへの影響」に `gh pr merge --squash --admin` と決定コメントの URL があること
- 上の「報告書が、main に無い文書を参照して読めない」「README の表の行が表の前提と違う種類の文書を指す」の 2 件は round 2 でも残る（確かめ方は実装前と同じ）

## 実装者メモ（round 2）

対象 head: d8a60792c6cf5dcf748157db445708386a0d32b6

1. 詰まった箇所: 手順 6: ローカルの `mise run verify` は、sandbox 内で `/tmp` の所有者が uid 65534 に見えるため、`docs/worklogs/issue-689.md` に記録のある `TMPDIR=/verify-tmp` の回避で通した
2. 曖昧だった文: 「本文の「対象」に `Implementer:` 行がある PR では、`docs/worklogs/issue-<N>.md` に `## 失敗の筋（実装前）` と、`## 失敗の筋（最終）` または round ごとの `## 失敗の筋（round <R> の最終）` があることを確かめる。」（`.agents/skills/review-pr/SKILL.md`「2. 検査する」）
3. 仮定と解釈: 調査の報告 PR は入口 B の「報告ファイルだけ」により作業ログを置かないと解釈し、round 1 では PR 本文だけで検証記録を示した。開発リードの指示により、作業ログを置くことに変えた。公開版の粒度は README の追加行と同じと置き、Issue #570 の題名にある観点名は残してよいと解釈した（選ばなかった解釈: 観点名も伏せる）
4. 足りなかった情報・検証手段: 公開版に残してよい語の基準が手順書に無く、判断は 2 ラウンドともレビューに委ねた。詳細版の恒久の置き場（`docs/agents/human-actions.md` の H38）は未決で、暫定でリポジトリの外の作業場に置いている
5. 改善案: `.agents/skills/review-pr/SKILL.md`の「2. 検査する」に「調査の報告 PR（ブランチが `agent/investigate-` で始まる）で作業ログを求めるかどうかを、`docs/agents/investigate-bug-details.md` の手順 5 とそろえる」を足す。`docs/agents/investigate-bug-details.md`の「手順 5 の詳細: 報告と Draft PR」に「公開版は影響と対処状況の概要に絞り、調査対象の具体的な箇所・経路・条件と確認の方法は書かない」を足す

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`receiving-code-review`
