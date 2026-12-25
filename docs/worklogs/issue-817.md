# Issue #817 の作業ログ

## 失敗の筋（実装前）

- packaged renderer と dev server で Origin が違うため、片方だけを許すともう片方で全滅する。対策: `pelway://app` と `http://localhost:5173` の両方を既定の厳密一致リストに入れる。
- `Access-Control-Allow-Origin: *` は制限にならず、どのサイトからも応答を読める。対策: 許可した Origin だけを echo し、不一致は routing 前に 403 で拒否する。
- preflight だけ許して実応答に `Access-Control-Allow-Origin` を付け忘れると browser は結局読めない。対策: preflight と actual request の両方で同じ判定を通し、生 HTTP 統合試験で headers を確かめる。
- `OPTIONS` が通常 routing へ落ちると 404/405 になる。対策: `Access-Control-Request-Method` を持つ `OPTIONS` を routing 前に preflight として扱う。
- 不正な Origin 文字列や `*` を設定で許すと、起動後に意図しない公開につながる。対策: startup 時に scheme と host だけの exact origin へ制限し、空要素・wildcard・path/query/fragment は失敗にする。

## 失敗の筋（round 1 の最終）

- packaged renderer と dev server で Origin が違うのに片方だけを許すと、もう片方で全滅する。確かめ方: `cors_config_defaults_to_electron_and_dev_server`。
- preflight だけ許して actual response に `Access-Control-Allow-Origin` を付け忘れると browser は応答を読めない。確かめ方: `preflight_allows_listed_origin`（応答の wire 詳細は PR-2）と `actual_requests_echo_only_allowed_origin_and_requests_without_origin_still_work`。
- 許可リストに無い Origin が routing に到達すると、状態変更系 endpoint まで届きうる。確かめ方: `disallowed_origin_is_rejected_before_routing`。
- browser の GET/preflight が `Content-Length` を省略すると、従来の 400 扱いでは Electron から届かない。確かめ方: `browser_like_get_and_preflight_do_not_need_content_length` と `crates/pelway-http/tests/http.rs:541` の `content_length_must_be_single_decimal_and_te_rejected`。
- `*` や path/query/fragment を含む Origin を設定で許すと、意図しない公開や誤設定につながる。確かめ方: `cors_config_env_list_replaces_default_and_rejects_invalid`。

実装前の筋との対応: `Access-Control-Allow-Origin: *` の筋は wildcard 設定の拒否と exact origin echo の筋に統合した。`OPTIONS` が routing に落ちる筋は preflight を routing 前に処理する筋に統合した。Content-Length 省略の筋は実装中の browser-like 試験で見つけて足した。

## 失敗の筋の見直し（round 3）

codex の round 3 レビュー（head 446e8ef0）の must-fix から、次の筋を足す。

- 失敗の筋: 環境変数が UTF-8 でないとき未設定と同じ扱いだと、運用者が許可範囲を絞る設定を入れても既定の 2 Origin に黙って戻る。確かめ方: `cors_config_env_not_unicode_is_startup_error` が `NotUnicode` を起動失敗として確かめる。
- 失敗の筋: Origin の構文検査が実際のブラウザの Origin 形式とずれると、正当な IPv6 リテラル（`http://[::1]:5173`）を設定できず、逆に到達不能なポート（`http://localhost:65536`）や bracket 付きの名前（`http://[localhost]:5173`）を許す。確かめ方: `cors_config_origin_syntax_accepts_ipv6_and_rejects_bad_port_and_brackets`。
- 失敗の筋: ブラウザの同一オリジン GET は Origin を付けないため、DNS rebinding でループバックに届いた読み取り要求が Host を検査されないまま 200 を返しうる（Content-Length 省略を通した今回の変更で到達可能になった）。確かめ方: `host_outside_loopback_allowlist_is_rejected` と既存の全結合試験（ループバックの Host で従来どおり動く）。
- 失敗の筋: Origin の有無で応答が変わるのに Origin なし応答へ `Vary: Origin` が無いと、共有キャッシュが ACAO の無い応答を許可 Origin 付きの要求へ再利用しうる。確かめ方: `responses_vary_by_origin_even_without_origin`。
- 失敗の筋: 204 の preflight 応答に `Content-Length` を付けると RFC 9110 §8.6 違反で、厳密な client/proxy が応答を不正として扱いうる。確かめ方: `preflight_no_content_has_no_content_length`。

## 実装者メモ（round 1）

対象 head: 8f315e8363af63543f30a27acea53e89ab16e551

1. 詰まった箇所: 手順 3・6: 静的 CSP は宛先を固定する必要があるのに server は random port だったため、#590/#757 と同じ暫定固定ポート `127.0.0.1:8787` を hatai の選択で使った。
2. 曖昧だった文: 「Electron からデモ用サーバーを呼べるようにする」（Issue #817「目的」）。
3. 仮定と解釈: 実際の client 通信層は #333 の範囲で、本 Issue は server の CORS と renderer の CSP をそろえる土台と解釈した。packaged renderer が `Origin: pelway://app` を送る点は Electron 実機では未検証の仮定である。
4. 足りなかった情報: Electron custom scheme の Origin serialization は Electron/version/privileges 依存で、依存 postinstall が止まっていた環境では実機確認できなかった。
5. 改善提案: #333 で実通信層を入れるときに Electron 実機で dev/packaged の Origin を観測する試験を足し、固定ポートを動的 discovery へ置き換えるか判断する。
6. 補足: verify を通すため、既存依存 `curve25519-dalek` の RustSec advisory だけを `cargo update -p curve25519-dalek --offline` で 5.1.0 に上げた（Cargo.lock のみ）。
7. TDD の履歴: red は `CorsConfig`/`serve_with_cors_config` 未定義の compile error、CSP の `connect-src` 未定義、browser-like GET で 400、green は `cargo test -p pelway-http`・`mise run client:verify`・`mise run verify`。使った seam は生 HTTP integration test seam。
8. 使ったスキル: grilling, implement-issue, tdd, rust-supply-chain, write-pull-request。参照した規則・文書: AGENTS.md の prior art first、docs/client-ui-testing.md。
9. CI の補足: 初回 run 46647055895 の `test (cargo test)` は checkout 前の mise tool install（typos checksum mismatch / packslip invalid JSON）で失敗し、製品コードは実行されていない。GitHub App には rerun 権限が無かったため、この記録 commit で新しい run を起こす。
10. CI の補足: run 46647720731 の `gitleaks (secrets)` も scan 前の mise tool install（nextest lock-time provenance verification failed）で失敗し、scan 本体は実行されていない。App では rerun できないため、この記録 commit で再度 run を起こす。
## 実装者メモ（round 2）

対象 head: cb028667b693d8fa962968ae8792825be9f5fda9

1. 詰まった箇所: 手順 9: Claude の must-fix は実装者メモ側の最終版の失敗の筋の欠落と README の設定例不足で、製品コードの誤りではなかった。依存 lock の余分な hunk は `[文書のずれ]` として戻した。
2. 曖昧だった文: 「許可リストは設定（環境変数）で決め、既定は pelway://app と loopback の開発サーバーだけ → 試験と設定の例」（Issue #817「受け入れ条件」）。
3. 仮定と解釈: 「設定の例」は README に実際にコピーできるカンマ区切りの例と、wildcard・path などを拒否する形の決まりを書くことと解釈した。
4. 足りなかった情報: `cargo update -p curve25519-dalek --offline` が `tempfile` の getrandom 参照まで動かすことは最初の diff レビューで気付けず、レビュー指摘で判明した。
5. 改善提案: 依存更新を含む PR では、更新対象 crate 以外の lock hunk を機械的に一覧して PR 本文と照合する確認を足す。
6. TDD の履歴: この round は文書と lockfile の修正で、red/green の対象は `mise run verify` の再実行と reviewer の指摘箇所の照合。使った seam は既存の生 HTTP integration test seam（変更なし）。
7. 使ったスキル: implement-issue, write-pull-request, rust-supply-chain。

## 実装者メモ（round 3）

対象 head: 1640d59598af6dbac1efd49b9249d143a2912953

1. 詰まった箇所: 手順 4: Host 検査を加えると既存の結合試験が送っていた `Host: demo.local`・`Host: d` が全部拒否に変わる。試験の引き渡しをポート込みの厳密形にするか裸のループバック名にするかで迷い、裸の形（`127.0.0.1`）も許す設計にして既存試験は置き換えだけで済ませた。
2. 曖昧だった文: 「ブラウザから届く要求の Host を待ち受け先に対応する許可リストと照合し、許可外の Host を拒否する回帰試験を加える」（codex round 3 must-fix、lib.rs:935）。
3. 仮定と解釈: ブラウザは Host を必ず付けるため、Host の無い要求はブラウザ外とみなして検査しない（Origin と同じ区別）。許可リストは `127.0.0.1`・`localhost` の裸の形と待ち受けポート付きの形の完全一致とし、セキュリティ上の効果はホスト名部分だけで決まる（rebinding では Host が attacker 名になる）が、レビューの「待ち受け先に対応する」に合わせてポート付きの形は厳密にした。
4. 足りなかった情報: ブラウザの同一オリジン GET が Origin を省略する条件と Chromium の Local Network Access の効き方は実機で確かめられず、Host 検査は多層防御として入れた。配布版の renderer が送る Origin も引き続き未検証。
5. 改善提案: 生 HTTP の結合試験が各ファイルで似た送信手順を持つので、Host を正しく付ける共通の試験クレートか手順に寄せると、入口の検査を変えたときの機械的な置き換えが要らなくなる。
6. TDD の履歴: red は `cors_config_origin_syntax_accepts_ipv6_and_rejects_bad_port_and_brackets`・`host_outside_loopback_allowlist_is_rejected`・`responses_vary_by_origin_even_without_origin`・`preflight_no_content_has_no_content_length` の 4 件（`cargo test -p pelway-http --test cors` で 8 passed / 4 failed）。green は同コマンドで 12 passed。clippy の `too_many_arguments` は `Admission` に束ねて解消。使った seam は既存の生 HTTP integration test seam。
7. 使ったスキル: implement-issue, tdd, write-pull-request。

## 失敗の筋（round 4 の最終）

分割後の現行 head に対応する最終版。確かめ方に（PR-2）とある試験は client 統合の wire 挙動の確認として PR-2 に置く。round 3 メモの試験名・件数は分割前の全体を指す。

- 筋: packaged renderer と dev server で Origin が違い、片方だけの許可だともう片方で全滅する。確かめ方: `cors_config_defaults_to_electron_and_dev_server`。
- 筋: preflight だけ許して actual response に `Access-Control-Allow-Origin` を付け忘れると browser は応答を読めない。確かめ方: `preflight_allows_listed_origin`（methods・headers・vary を含む）と `actual_requests_echo_only_allowed_origin_and_requests_without_origin_still_work`。
- 筋: 許可リストに無い Origin が routing に到達すると、状態変更系 endpoint まで届きうる。確かめ方: `disallowed_origin_is_rejected_before_routing` が preflight・実 GET・実 POST の 403・`origin_not_allowed`・`Access-Control-Allow-Origin` 非付与と、POST が保存されないこと（fixture の有効性は Origin 無しの positive control で確かめる）を確認。
- 筋: browser の GET/preflight は `Content-Length` を省略でき、従来の 400 扱いでは Electron から届かない。確かめ方: `http` ヘルパーが省略形で送るため preflight と GET の試験がこの経路を通ること（host 試験も）と、`crates/pelway-http/tests/http.rs:541` の既存拒否。
- 筋: `*` や path/query/fragment を含む Origin を設定で許すと意図しない公開になる。確かめ方: `cors_config_env_list_replaces_default_and_rejects_invalid`。
- 筋: 環境変数が UTF-8 でないとき未設定扱いだと、許可範囲を絞る設定が既定の 2 Origin に黙って戻る。確かめ方: `cors_config_env_not_unicode_is_startup_error`。
- 筋: Origin の構文検査がブラウザの形式とずれると、正当な IPv6 リテラルを拒否し到達不能なポートや bracket 付きの名前を許す。確かめ方: `cors_config_origin_syntax_accepts_ipv6_and_rejects_bad_port_and_brackets`。
- 筋: ブラウザの同一オリジン GET は Origin を付けないため、Host を検査しないと DNS rebinding の読み取りが 200 を返しうる。確かめ方: `host_outside_loopback_allowlist_is_rejected` と既存の全結合試験。
- 筋: Origin の有無で応答が変わるのに `Vary: Origin` が無いと共有キャッシュが誤用する。確かめ方: `responses_vary_by_origin_even_without_origin`（PR-2）。
- 筋: 204 の preflight に `Content-Length` を付けると RFC 9110 §8.6 違反。確かめ方: `preflight_no_content_has_no_content_length`（PR-2）。

## 実装者メモ（round 4）

対象 head: 本コミット

1. 詰まった箇所: 手順 6: 実 POST 試験の追加で pr-size（+800）を超えるため、host 試験の否定例のテーブル化・helper の集約に加え、`browser_like_get_and_preflight_do_not_need_content_length` と preflight 応答の wire 詳細を PR-2 に移した。
2. 曖昧だった文: 「既存の有効な投稿用 fixture を使い」（両 reviewer の must-fix）。decisions.rs の作成経路が fixture として最小で、保存の確認も GET 一覧で完結すると判断した。
3. 仮定と解釈: fixture の有効性は Origin 無しの同じ POST が保存される positive control で確かめ、一覧の question の出現数が 1（control のみ）で拒否分が保存されないことを確かめる（一覧は decider 基準なので actor は decider）。
4. 足りなかった情報: なし。
5. 改善提案: 生 HTTP 送信の重複は round 3 メモのとおり。pr-size 上限に対して結合試験の行数の重みが大きいので、共通の試験クレート化で各行数も減る見込み。
6. TDD の履歴: 実 POST の 403・未保存は実装済みの振る舞いの回帰試験。初回は positive control の actor を requester にして失敗（一覧は decider 基準）→ decider に直して green 8/8（`cargo test -p pelway-http --test cors`）。
7. 使ったスキル: implement-issue, tdd。

## 実装者メモ（round 5、対象 head: 本コミット）

1. 詰まった箇所: 残り 7 行で preflight の wire 表明を戻すため、`http` を Content-Length 省略型にし、長い値は let・type alias・helper 化で rustfmt の複数行化を避けた。空 body の明示 `Content-Length: 0` は http.rs/edge.rs の従来経路に残ると判断。
2. 仮定: 「戻す」は methods・headers・vary の 3 値と解釈。browser_like は GET 省略（host 試験）と preflight 省略（`http` の全試験）で重複になるため PR-2 にも置かない。
3. TDD: 実装済み振る舞いの回帰復元で red なし。cors 8/8 green。スキル: implement-issue。

## 完了メモ（PR-2）

- CSP の決め方: 開発版と配布版でデモサーバーの接続先は同じ既定値 `http://127.0.0.1:8787` とし、renderer の `connect-src` は `'self'` とこの Origin だけに絞る。`'self'` は `default-src` で既に許していた同一オリジン接続を残し、開発版では Vite の HMR に必要である。
- ページの Origin は開発版が `http://localhost:5173`、配布版が `pelway://app` と違うため、サーバー側の CORS はこの 2 つを既定で許す。接続先そのものは開発版と配布版で同じである。
- `PELWAY_SERVER_URL` で固定ポート以外を使う経路は #333 の main にあるが、静的な CSP は env に追随しない。固定ポート以外で renderer の通信を使うときは、#757 が接続先の決定と `connect-src` の見直しを同じ変更で行う。
- ブラウザ wire 挙動の回帰試験は `default_serve_uses_default_origins_when_env_is_absent`・`responses_vary_by_origin_even_without_origin`・`preflight_no_content_has_no_content_length` の 3 件。実装は PR-1 にあり、この PR は client 統合で意味を持つ確かめ方を追加した。
