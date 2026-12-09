# Issue #1013 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: nextest が 4 試験を別プロセスで並走させると、陽性対照の `bait.txt` を別プロセスの全体走査が共有 sandbox で見つけて失敗する
  確かめ方: `cargo nextest run -p pelway-client-ui --test no_body_persist` を繰り返し実行し、4 試験が互いの残り物で落ちないことを確認する。決定的な確認として `sandbox_dir_is_scoped_to_the_test_process` がプロセスごとの sandbox を要求する
- 失敗の筋: `sandbox_lock` はプロセス内 `Mutex` のため nextest の別プロセス間では排他できず、共有ディレクトリのままでは競合が残る
  確かめ方: `sandbox_dir` がプロセスごとの一意な leaf を返すことを `cargo nextest run -p pelway-client-ui --test no_body_persist sandbox_dir_is_scoped_to_the_test_process` で確認する

## 実装者メモ（round 1）

対象 head: 8977622cd0cecf27eb491b21cbb1f02addb4f2a4

1. 詰まった箇所: 手順 4 の red 確認: 1 回目のビルドは disk full（`No space left on device`）でテストまで進まず、`mbx gc` で cache を整理したあと rustup の cargo で red を確かめた。受け入れ条件の 20 回と個別 4 試験は、disk 回復後に `cargo nextest` の通常の入口で実行し直した。`mise run verify` は serde_json 1.0.154 の advisory で失敗し、origin/main の Cargo.lock も同じ版だったため、検証を通すために cached registry にある patch 版 1.0.157 へ `cargo update -p serde_json --precise 1.0.157 --offline` で上げた。`mise run verify` は sandbox 内で `/tmp` が nobody 所有に見える環境のため、開発リードの許可に基づき所有する `/dev/shm` の一時ディレクトリを `TMPDIR` にして実行し、rc=0（`Finished in 293.00s`）だった。
2. 曖昧だった文: 「恒久策の案：試験ごとに別の sandbox を使うか、nextest の直列化（`.config/nextest.toml` の test group）かプロセス間ロックで陽性対照と全体走査を分ける」（Issue #1013 の背景・前提）。3 案のどれを採るかは書かれていなかった。
3. 仮定と解釈: nextest がテストを別プロセスで実行するなら、プロセス番号と初期化時刻を含む leaf で sandbox を分けるだけで並走プロセスの干渉を取り除ける。cargo test の同じプロセス内では leaf を共有するため、既存の `sandbox_lock` は残す。nextest の test group やプロセス間ロックは選ばなかった。
4. 足りなかった情報・検証手段: mbx の managed target への移動は `Invalid cross-device link` で続行扱いになり、cache の再利用と target の配置が環境で安定しない。今回は disk を整理したあとの通常の `cargo nextest` で目的の検証は通ったが、mbx 自体の切り分けはしていない。
5. 改善案: `.agents/skills/mbx/SKILL.md` の「Diagnose before changing cache policy」に「`No space left on device` のときは `mbx gc --dry-run` で対象を確かめてから `mbx gc` し、cache eviction で再現性が変わることを記録する」と足す。

使ったスキル: implement-issue、rust-testing、mbx

## 失敗の筋（最終）

- 失敗の筋: nextest が 4 試験を別プロセスで並走させると、陽性対照の `bait.txt` を別プロセスの全体走査が共有 sandbox で見つけて失敗する
  確かめ方: `cargo nextest run -p pelway-client-ui --test no_body_persist` の 20 回連続実行と、`sandbox_dir_is_scoped_to_the_test_process` でプロセスごとの leaf を確認する
- 失敗の筋: cargo test が複数の試験を同じプロセスで並走させると、同じ leaf を使う試験どうしが陽性対照を拾う
  確かめ方: `sandbox_lock` を残し、(a)(c)(d)(f) が同じプロセス内では直列になることを `crates/pelway-client-ui/tests/no_body_persist.rs` で確認する
- 失敗の筋: `target/` が worktree 外への symlink の環境で、退避先 `.gdpr-13-sandbox` に leaf を作れず、外へ書くか走査対象から sandbox が外れる
  確かめ方: `scan_root_symlink_resolving_outside_is_rejected_and_not_walked` と `scan_roots_stay_inside_the_worktree` で、worktree 内解決と退避先の確認を行う

## 実装者メモ（round 2）

対象 head: 91a2f90ffe026e903415df71d9932dbc5a40fbdf

1. 詰まった箇所: 回帰試験の red 確認: 最初の `shared_parent_scan_covers_base_and_ignores_foreign_process_leaves` は `TMPDIR` を共通の親に見せた経路だけを確かめ、環境変数の追加対象が無い場合の基盤直下の欠落を別に確かめていなかった。断言を `env なし` の経路にも分けてから red（外部プロセス leaf の canary を拾う）を確かめた。
2. 曖昧だった文: 「環境変数経由の走査範囲を保ったまま陽性対照と走査が重ならないようにし、共通の親が走査対象に含まれる場合を回帰試験に加えてください」（レビュー `run=7481461613` の must-fix）。「走査範囲を保つ」と「陽性対照と重ならない」を両立させる境界が書かれていなかった。
3. 仮定と解釈: プロセスごとの leaf はこの試験が実行時に作る陽性対照の置き場で、クライアントの出力先ではない。そのため基盤ディレクトリ直下と自分の leaf は走査し、ほかのプロセスに属する leaf だけを再帰走査から外せば、従来の検出範囲とプロセス隔離を両立できると解釈した。退避先の検査は実際の `target/` を壊さず、自分の leaf の中に外を指す `target` symlink を持つ fixture root を作って確かめる。
4. 足りなかった情報・検証手段: round 1 では、main が検出していた基盤ディレクトリ直下の範囲を leaf だけの走査で外していたことと、退避分岐が通常の `target/` では検査できないことが分かっていなかった。プロセスの環境変数を変えずに走査ルートを確かめるため、`scan_roots_for` に環境の読み取りを渡せる形が必要だった。
5. 改善案: `.agents/skills/rust-testing/SKILL.md` の並行テストの扱いに「テスト専用の一時領域を共有基盤の下に分けるときは、共有基盤自体の検出範囲を落とさないか、ほかのプロセスの領域を除く規則を回帰テストで固定する」と足す。

使ったスキル: implement-issue、rust-testing

## 失敗の筋（round 2 の最終）

- 失敗の筋: 環境変数が `target/gdpr-13-sandbox`・`.gdpr-13-sandbox` またはその祖先を指すと、別プロセスの leaf にある陽性対照を全体走査が拾って失敗する
  確かめ方: `shared_parent_scan_covers_base_and_ignores_foreign_process_leaves` で、共通の親を走査対象に残しつつ外部プロセスの leaf を拾わないことを確認する
- 失敗の筋: 自分のプロセス専用 leaf だけを走査すると、`target/gdpr-13-sandbox` や退避先の直下に残った本文入りファイルを検出できない
  確かめ方: `shared_parent_scan_covers_base_and_ignores_foreign_process_leaves` で、環境変数の追加対象が無い場合も基盤ディレクトリが走査対象に残り、基盤直下の canary を検出することを確認する
- 失敗の筋: cargo test が複数の試験を同じプロセスで並走させると、同じ leaf を使う試験どうしが陽性対照を拾う
  確かめ方: `sandbox_lock` を残し、(a)(c)(d)(f) が同じプロセス内では直列になることを `crates/pelway-client-ui/tests/no_body_persist.rs` で確認する
- 失敗の筋: `target/` が worktree 外への symlink の環境で、退避先 `.gdpr-13-sandbox` に leaf を作れず、外へ書くか走査対象から sandbox が外れる
  確かめ方: `sandbox_falls_back_to_worktree_and_is_scanned` で、外を指す `target` symlink を持つ fixture root に対して退避先の leaf を選び、その leaf が走査対象になることを確認する
