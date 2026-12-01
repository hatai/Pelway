# Issue #817 の作業ログ

## 失敗の筋（実装前）

- packaged renderer と dev server で Origin が違うため、片方だけを許すともう片方で全滅する。対策: `pelway://app` と `http://localhost:5173` の両方を既定の厳密一致リストに入れる。
- `Access-Control-Allow-Origin: *` は制限にならず、どのサイトからも応答を読める。対策: 許可した Origin だけを echo し、不一致は routing 前に 403 で拒否する。
- preflight だけ許して実応答に `Access-Control-Allow-Origin` を付け忘れると browser は結局読めない。対策: preflight と actual request の両方で同じ判定を通し、生 HTTP 統合試験で headers を確かめる。
- `OPTIONS` が通常 routing へ落ちると 404/405 になる。対策: `Access-Control-Request-Method` を持つ `OPTIONS` を routing 前に preflight として扱う。
- 不正な Origin 文字列や `*` を設定で許すと、起動後に意図しない公開につながる。対策: startup 時に scheme と host だけの exact origin へ制限し、空要素・wildcard・path/query/fragment は失敗にする。

## 実装者メモ（round 1）

対象 head: 8f315e8363af63543f30a27acea53e89ab16e551

1. 詰まった箇所: 手順 3・6: 静的 CSP は宛先を固定する必要があるのに server は random port だったため、#590/#757 と同じ暫定固定ポート `127.0.0.1:8787` を hatai の選択で使った。
2. 曖昧だった文: 「Electron からデモ用サーバーを呼べるようにする」（Issue #817「目的」）。
3. 仮定と解釈: 実際の client 通信層は #333 の範囲で、本 Issue は server の CORS と renderer の CSP をそろえる土台と解釈した。packaged renderer が `Origin: pelway://app` を送る点は Electron 実機では未検証の仮定である。
4. 足りなかった情報: Electron custom scheme の Origin serialization は Electron/version/privileges 依存で、依存 postinstall が止まっていた環境では実機確認できなかった。
5. 改善提案: #333 で実通信層を入れるときに Electron 実機で dev/packaged の Origin を観測する試験を足し、固定ポートを動的 discovery へ置き換えるか判断する。
6. 補足: verify を通すため、既存依存 `curve25519-dalek` の RustSec advisory だけを `cargo update -p curve25519-dalek --offline` で 5.1.0 に上げた（Cargo.lock のみ）。
7. TDD の履歴: red は `CorsConfig`/`serve_with_cors_config` 未定義の compile error、CSP の `connect-src` 未定義、browser-like GET で 400、green は `cargo test -p pelway-http`・`mise run client:verify`・`mise run verify`。使った seam は生 HTTP integration test seam。
8. 使ったスキル: grilling, implement-issue, prior-art-first, tdd, seam-tdd, rust-error-handling, rust-cargo-verification, client-ui-testing, rust-supply-chain, write-pull-request。
9. CI の補足: 初回 run 46647055895 の `test (cargo test)` は checkout 前の mise tool install（typos checksum mismatch / packslip invalid JSON）で失敗し、製品コードは実行されていない。GitHub App には rerun 権限が無かったため、この記録 commit で新しい run を起こす。
10. CI の補足: run 46647720731 の `gitleaks (secrets)` も scan 前の mise tool install（nextest lock-time provenance verification failed）で失敗し、scan 本体は実行されていない。App では rerun できないため、この記録 commit で再度 run を起こす。
