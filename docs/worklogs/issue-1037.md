# Issue #1037 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: Trunk 側の `createsPrsForTestingBranches` が true のままだと、キューがテスト用ドラフト PR を作り、同じコミットに対して push トリガーと pull_request トリガーの両方で verify が走る。
  確かめ方: `GET https://api.trunk.io/v2/merge-queues` のレスポンスで、main 向けキューの `config.createsPrsForTestingBranches` が `false` であることを読む。読み取りの結果をこの作業ログに残す。
- 失敗の筋: リポジトリ側の `trunk-merge/**` 受け口があっても Trunk 側が Draft PR モードのままだと、テスト用ドラフト PR で pull_request トリガーの verify が起動し、二重 CI が残る。
  確かめ方: 切替後にキューを通った PR の `trunk-merge/**` の head SHA について、`scripts/agent-gh dev api "repos/hatai/Pelway/actions/runs?per_page=30"` の run 一覧で、同じ SHA の verify が push 由来だけで pull_request 由来と両立しないことを確かめる。run の URL とイベントの読み取りをこの作業ログに残す。
- 失敗の筋: 文書が Draft PR モード前提のまま残ると、後続の運用で二重 CI を正常な状態と誤認する。
  確かめ方: `docs/dev-environment.md` の CI の節に、キューの検証が Push-Triggered モードでテスト用ドラフト PR を作らない旨があることを引用で確かめる。`rg -n "Push-Triggered|createsPrsForTestingBranches" docs/` で場所を確かめる。

## 失敗の筋の見直し（round 2）

変化なし（理由: この round は main の取り込みと外部設定の読み取り結果の記録だけで、リポジトリ内の挙動を変えない）。

## Trunk API の確認（切替前）

- ローカルの環境変数と fnox の effective configuration に `TRUNK_API_TOKEN` は無かった。T3 の秘密入力カードも `cancelled` で終わり、このスレッドでは Trunk API の資格情報を得られなかった。
- 資格情報なしで `ax https://api.trunk.io/v2/merge-queues` を実行した結果は HTTP 403 で、body は `RBAC: access denied` だった。API での読み取りと PATCH はどちらも実行できない。

## リポジトリ側の検証

- `TMPDIR=/dev/shm mise run verify` は exit 0 で終わった（ログ: `/tmp/pelway-issue-1037-scratch/verify-rerun.log`）。最初の実行は `target/debug` / `target/check/debug` 配下のファイルが途中で消えた環境要因で失敗し、再実行で通った。
- round 2 では main merge 後の head で `TMPDIR=/dev/shm MBX_DISABLE=1 mise run verify` を実行し、exit 0 で終わった（ログ: `/tmp/pelway-issue-1037-scratch/verify-round2.log`）。
- `rg -n "Push-Triggered|createsPrsForTestingBranches" docs/` は `docs/dev-environment.md` とこの作業ログに一致がある。

## 切替後の確認（2026-12-08）

- hatai の申告: 2026-12-08 17:22 JST に Trunk Merge Queue の **Draft PR Creation** をオフにした。これは申告の記録で、API での確認ではない。
- このスレッドの環境変数と fnox の effective configuration には `TRUNK_API_TOKEN` が無いままだった。したがって `GET /v2/merge-queues` の `config.createsPrsForTestingBranches` は未確認で、false と確かめたことにはしない。
- GitHub のルールセット `main`（id `26958258`）は `enforcement: active`、対象は `~DEFAULT_BRANCH`。rule は `deletion`、`non_fast_forward`、`required_status_checks`、`pull_request` だった。`required_status_checks` は `mise run verify` だけで `integration_id: 15368`、`strict_required_status_checks_policy: false`。`apps/github-actions` の読み取りでは id `15368` は GitHub Actions だった。`pr-size` は ruleset の required status check に入っていなかった。
- 同じ ruleset の `pull_request` rule は `required_approving_review_count: 0`、`allowed_merge_methods: [merge, squash, rebase]` だった。`bypass_actors` の配列は空だった。
- ほかに active の ruleset `main-1`（id `28631855`）があり、`refs/heads/main` に `deletion` と `non_fast_forward` だけを課していた。`main-2`（id `28631856`）は disabled だった。
- Classic branch protection の `repos/hatai/Pelway/branches/main/protection` は pelway-dev の token では HTTP 403 `Resource not accessible by integration` で読めなかった。
- 切替時刻（2026-12-08 08:22 UTC）以降の直近 Actions run の読み取りでは、`trunk-merge/` で始まる branch の run は 0 件、`verify` の push 由来 run も pull_request 由来 run も 0 件だった。remote に `refs/heads/trunk-merge/*` は無かった。切替後にキューを通った PR はまだ観測できていない。
- 切替後に更新された直近 50 件の PR のうち、head branch か author に `trunk` を含むものは無かった。

## 残る外部確認

- Trunk API token をこのスレッドで得られなかったため、hatai の申告どおり `createsPrsForTestingBranches=false` になっているかは未確認。更新権限または読み取り権限を持つ API token が必要。
- 切替後にキューを通った PR がまだ無いため、`trunk-merge/**` push 由来 verify run、同 SHA の pull_request 由来 verify が無いこと、必須チェック `mise run verify` でのマージは未確認。

## 実装者メモ（round 1）

対象 head: 985f8cabbd083af74e0ddec6b712374f0435933e

1. 詰まった箇所: Trunk API: ローカルの環境変数と fnox に `TRUNK_API_TOKEN` が無く、無資格の `GET /v2/merge-queues` は HTTP 403 だった。T3 の秘密入力カードは `cancelled` で資格情報を得られなかった
2. 曖昧だった文: 「API キーが権限を持たないときは、hatai が UI で切り替えたあと同じ読み取りで確かめる。」（Issue #1037「受け入れ条件」）
3. 仮定と解釈: API キー不在は「権限を持たない」と同じく実装担当では設定を変えられない状態と解釈した。文書更新は先行して用意し、設定の確認と切替後検証は hatai の UI 操作かトークン提供を待つ
4. 足りなかった情報・検証手段: 読み取り専用でもよいので Trunk API token が無く、キュー設定の現在値を API で確認できない
5. 改善案: `.agents/skills/implement-issue` の「止まる条件」に、外部サービスの資格情報が無く受け入れ条件の確認コマンドを実行できない場合の行を足す

使ったスキル: `.agents/skills/implement-issue`、`ja-text-communication`、`fnox`、`ax`

## 実装者メモ（round 2）

対象 head: 52d8fc03d9627a95f8348a9e8f31673c3057e615（main の merge を含む push のため、この実装コミットは GitHub App の Verified 署名に書き換えられなかった）

1. 詰まった箇所: Trunk API token が無く、`createsPrsForTestingBranches=false` の API 確認はできなかった。今回は開発リードの指示で未確認のまま記録し、Trunk・GitHub の設定は変えずに読み取り可能な GitHub 側の状態だけを確かめた
2. 曖昧だった文: 「切り替え後の確認を、読み取りで確かめられる範囲で行う」（開発リードの再開指示）
3. 仮定と解釈: hatai の 2026-12-08 17:22 JST の切替は申告として記録し、API で確かめた事実にはしないと解釈した。切替後の queue 実例が無いため、push 由来 verify だけが走ることと必須チェックでのマージは未確認のまま残すと解釈した
4. 足りなかった情報・検証手段: Trunk API token と、切替後にキューを通った PR。main を merge した push では `agent-gh-resign` が merge commit を API で表現できず、実装コミットも署名なしのまま残った
5. 改善案: 手順書に、main merge を含むブランチで実装者メモの「対象 head」が署名付きに書き換えられない場合の記録方法を足す

使ったスキル: `.agents/skills/implement-issue`、`ja-text-communication`、`fnox`、`ax`
