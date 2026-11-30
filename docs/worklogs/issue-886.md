# Issue #886 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `curve25519-dalek` を 5.1.0 へ上げても `Cargo.lock` 内に 5.0.0 が残り、`cargo deny` の advisories チェックが失敗し続ける
  確かめ方: `cargo deny check advisories` と `cargo tree --invert curve25519-dalek`
- 失敗の筋: `cargo update -p curve25519-dalek` が `curve25519-dalek` 以外の依存まで動かし、障害対応の差分が大きくなる
  確かめ方: 更新後の `git diff -- Cargo.lock` で変更した package が `curve25519-dalek` だけであることを確認する
- 失敗の筋: `curve25519-dalek` 5.1.0 がワークスペースの Rust 1.99.1 でビルドできず、または `ed25519-dalek` 3.0.0 と仕様上両立せず、コンパイルが落ちる
  確かめ方: `cargo test -p pelway-audit-checkpoint` と `cargo test -p pelway-auth`、最後に `mise run verify`
- 失敗の筋: 依存更新によって Ed25519 の署名・検証の振る舞いが変わり、監査チェックポイントの既存データや改ざん検出が壊れる
  確かめ方: `cargo test -p pelway-audit-checkpoint`（`tests/compat.rs`・`tests/tamper.rs`・`tests/formats.rs` を含む）
- 失敗の筋: `openidconnect` 経由で `ed25519-dalek` を使う認証スパイクが、依存更新後にコンパイルまたは既存の認証フロー試験で壊れる
  確かめ方: `cargo test -p pelway-auth`


## 失敗の筋（最終）

- 失敗の筋: `curve25519-dalek` を 5.1.0 へ上げても `Cargo.lock` 内に 5.0.0 が残り、`cargo deny` の advisories チェックが失敗し続ける
  確かめ方: `cargo deny check advisories` と `cargo tree --invert curve25519-dalek`
- 失敗の筋: `cargo update -p curve25519-dalek` が `curve25519-dalek` 以外の依存まで動かし、障害対応の差分が大きくなる
  確かめ方: 更新後の `git diff -- Cargo.lock` で変更した package が `curve25519-dalek` だけであることを確認する
- 失敗の筋: `curve25519-dalek` 5.1.0 がワークスペースの Rust 1.99.1 でビルドできず、または `ed25519-dalek` 3.0.0 と仕様上両立せず、コンパイルが落ちる
  確かめ方: `cargo test -p pelway-audit-checkpoint` と `cargo test -p pelway-auth`、最後に `mise run verify`
- 失敗の筋: 依存更新によって Ed25519 の署名・検証の振る舞いが変わり、監査チェックポイントの既存データや改ざん検出が壊れる
  確かめ方: `cargo test -p pelway-audit-checkpoint`（`tests/compat.rs`・`tests/tamper.rs`・`tests/formats.rs` を含む）
- 失敗の筋: `openidconnect` 経由で `ed25519-dalek` を使う認証スパイクが、依存更新後にコンパイルまたは既存の認証フロー試験で壊れる
  確かめ方: `cargo test -p pelway-auth`

実装前の筋はすべて最終差分に関係するため残した。外した筋はない。

## 実装者メモ（round 1）

対象 head: d4bea99b34b0253777b683552554d40e22c8ceb4

1. 詰まった箇所: 手順 6: 1 回目の `mise run verify` は `.agents/skills/verify-pelway/verify-run.test.sh` で失敗した。sandbox の `/tmp` の所有者が 65534 で、`dir_chain_safe` が sticky であっても owner root/self の条件に合わないためだった。`TMPDIR=/dev/shm/pelway-886-tmp` では同じ単体試験が exit 0 だった。この sandbox では `/dev/shm` がコマンドごとに初期化されるため、最終実行ではディレクトリの作成と `mise run verify` を同じ shell に入れた。
2. 曖昧だった文: 「署名・監査チェックポイントなど、curve25519 を使う機能の動作が壊れていないことを確認している」（Issue #886 の受け入れ条件）— 「など」の範囲と確かめる試験が示されていない。
3. 仮定と解釈: 仮定: `cargo update` が副次的に選び直した `tempfile` の `getrandom 0.3.4` は障害対応の最小差分に含めず、依存範囲を満たす main 側の `getrandom 0.4.3` を残してよい。解釈: 「など」は `ed25519-dalek` を直接使う `pelway-audit-checkpoint` と `openidconnect` 経由で使う `pelway-auth` の既存試験、および `mise run verify` で確かめる。選ばなかった解釈: AVX-512 環境を新しく用意して実攻撃条件を再現する（この環境では backend と CPU 機能の組合せを受け入れ条件から一意に決められない）。
4. 足りなかった情報・検証手段: Issue の受け入れ条件に `→` の確かめ方、到達点、規模の見積もり、採用する方式が無かった。`rust-supply-chain` が指す `docs/agents/rust.md` は存在せず、MSRV は `mise.toml` と `mise exec -- rustc --version`（1.99.1）で確かめた。
5. 改善案: `.agents/skills/write-issue/SKILL.md` の「受け入れ条件の書き方」に「全 PR を止める障害の緊急 Issue でも、確かめ方の矢印と到達点は省略しない」を足す。`.agents/skills/implement-issue/SKILL.md` の「よくある失敗」に sandbox の `/tmp` の所有者が root/self でないときは `TMPDIR=/dev/shm/<run 固有>` で verify を実行する切り分けを足す。

使ったスキル: implement-issue, write-pull-request, pr-watch, rust-supply-chain, rust-security, command-team, diagnosing-bugs, ja-text-communication

## 実装者メモ（round 1 再対応）

対象 head: edadea7fe479bc45906f43d204d0d34b40296879

1. 詰まった箇所: 手順 9: GLM の approve に `[文書のずれ]` の nit があり、参照先のない `docs/dev-environment.md` の「よくある失敗」を実在する `.agents/skills/implement-issue/SKILL.md` の「よくある失敗」に直した。
2. 曖昧だった文: 「あなたは head を変えずに待ってください（push しない）」（開発リードの指示）
3. 仮定と解釈: 指示は GLM の初回レビューを待つ間の待機指示と解釈し、印付き nit の修正が必要になった後は hatai の決定コメント（https://github.com/hatai/Pelway/issues/886#issuecomment-7273092397）にある「head が変わった場合は新しい head で approve を取り直す」手順に従う。例外の範囲は #887 に限り、Codex approve の代わりに同じ head の GLM と Claude approve とすることだけとする。
4. 足りなかった情報・検証手段: 外部に立てた GLM レビューは `run=` と effort を末尾行に持たず、委託記録に結べない。`mkdir -p /dev/shm/pelway-886-tmp && TMPDIR=/dev/shm/pelway-886-tmp mise run verify` → exit 0、`Finished in 278.24s`。
5. 改善案: 外部投入のレビューにも、担当・モデル・effort・紐付ける run または投入記録の書式を決める。

使ったスキル: implement-issue, write-pull-request, pr-watch, receiving-code-review
