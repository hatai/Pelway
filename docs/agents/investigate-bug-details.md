# Investigate Bug: 条件つきの詳細手順

skill `investigate-bug`（`.agents/skills/investigate-bug/SKILL.md`）から、特定の条件でだけ必要になる詳細を移した文書。各節の冒頭に読む条件を書く。

この文書は止まる条件を足しも外しもしない。止まる条件は skill `investigate-bug` の SKILL.md（骨格）の「止まる条件」と各手順の「このステップで止まる条件」に書いてある。読む条件に当たったのにこの文書または節を読めないときは、骨格の決まりに従って止まる。この文書と骨格が食い違うときは骨格に従う。

## 手順 3 の詳細: 領域ごとに読む文書

読む条件: 手順 3 で失敗する試験を書くとき、または対象の領域が `client/` の Electron・Octane の画面、止まる・応答が無い・ロック（`pelway-runner`、`pelway-gateway`、tokio、台帳の `Mutex`）、DB（`pelway-db`、SQL、RLS）のどれかに当たるとき。

- 失敗する試験を書くときは `.agents/skills/rust-testing/SKILL.md` の「Integration Tests」
  「Testing Commands」を読む。非同期の絡む再現は同じファイルの「Async Tests」も読む。
  タイミングが絡む再現は `sleep` の長さに頼らず、条件の成立を待つ書き方にする
  （`sleep` に頼る再現は手元で通っても再現の証拠にならないため）。
- 対象の領域が次に当たるときは、表の文書を読んでから掘る。その領域の典型的な原因を先に
  当てると、コードを端から読むより早く絞れる。当たらない領域では読まない。

  | 対象の領域 | 読むもの |
  |---|---|
  | `client/` の Electron・Octane の画面: 見えない、更新されない、レイアウトが崩れる、IPC が届かない | `docs/adr/0014-desktop-client-electron.md`、`client/README.md`、`client/` の既存の試験（`client/packages/ui/src/Greeting.test.tsx`、`client/apps/desktop/src/main/security.test.ts`、`client/apps/desktop/src/preload/bridge.test.ts` など） |
  | 止まる・応答が無い・ロック（`pelway-runner`、`pelway-gateway`、tokio、台帳の `Mutex`）: ハング、デッドロック、poison、取りこぼし | `.agents/skills/m07-concurrency/patterns/common-errors.md` と、`.agents/skills/m07-concurrency/SKILL.md` の「Error → Design Question」。async の経路（tokio）なら `.agents/skills/rust-async-patterns/SKILL.md` の「Best Practices」の「Don'ts」（await をまたぐロック、async の中の `std::thread::sleep` など、ハングの典型） |
  | DB（`pelway-db`、SQL、RLS）: 行が見えない・見えすぎる、ロック待ち、遅い | `.agents/skills/supabase-postgres-best-practices/references/` のうち症状に合うもの（`security-rls-*`、`lock-*`、`monitor-*`、`query-*`）。sqlx のクエリのコードは `.agents/skills/sqlx-postgres/SKILL.md` |

  表の外部スキルは取り込み品で、使い方は skill `investigate-bug` の「外部スキルの使い方」に従う。`client/` の案内はリポジトリ内の正本と既存の試験を読む。

## 手順 4 の詳細: 脆弱性の疑いの見分け方

読む条件: 手順 4 で、原因が「権限の無い人が他人のデータを読める・変えられる」「認証・認可を迂回できる」「秘密が漏れる」のどれかにつながりうるとき。

- 3 つに触れるかの見分けには、skill `security-review`（`.agents/skills/security-review/SKILL.md`）
  の「1. ファイルごとに危険度を決める」の HIGH の行と、「3. 観点の一覧を当てる」の
  「安全でない既定値（fail-open）」と「Pelway 固有の観点」の「秘密の露出」を使う。
  原因が HIGH の領域（`unsafe`、gateway、監査など）にあるだけでは疑いに当たらない。
  3 つのどれかの結果につながるかで決める。
- 疑いに当たらないときの判断の理由は、同じ skill の所見の形（根拠の `file:line` と、
  誰が・どの入力で・何を得るかの筋書き）で書く。
- `security-review` の「決まり」と手順 2・4・5（PR の差分を読む、`agent-gh review`、
  投稿の形、筋書きを書けない懸念を所見にしない）は PR レビュー用なので、調査には
  当てはめない。調査では、筋書きを書き切れなくても骨格の「迷ったら疑い」に従う。

## 輸入スキル: 試行の割り当てでの diagnosing-bugs

読む条件: 指揮役が試行として明示した割り当てで、輸入スキル `diagnosing-bugs` を使うとき。

指揮役が試行として明示した割り当てでは、証拠集めと根本原因の方法として輸入スキル
`diagnosing-bugs`（`.agents/skills/diagnosing-bugs/SKILL.md`）を読んで使う。試行と明示
されていない割り当てでは使わない（通常運用への移行は hatai が別に判断する）。

読み替え:

- Phase 1〜Phase 4 を採用する。Phase 4 の計装は手元の環境に限る（本番・共有環境は
  読み取り専用のまま）。
- Phase 5（修正と回帰テスト）は含めない。調査は修正案の提示まで。
- Phase 6 は計装と一時成果物の後片付けだけとし、修正の成功確認は含めない。
- 再現ループを作れない場合は上流の厳格な規則（ループ無しでは仮説へ進まない）に従わず、
  試した内容と証拠と未確定事項を報告する。
- 必須の情報が不足する場合は、質問と `needs-info` ラベルを残し、進められる調査と
  回答待ちの作業を区別する。
- HITL 用テンプレート（`scripts/hitl-loop.template.sh`）と同梱スクリプトは使わない。

取り込みの discipline（輸入スキル全般）は skill `investigate-bug` の「輸入スキル（mattpocock/skills）」に従う。

試行の割り当てでは、最初の報告に、起動時のリポジトリの版（`git rev-parse HEAD`）、
実際に読んだ解決先のパス（`.agents/skills/<name>/SKILL.md`）、補助文書の可読性を記録する。
