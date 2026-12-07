# Issue #1038 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: docs 系だけの差分でも lint・test が cargo の依存取得・コンパイル・検査を実行し、docs だけの PR で無駄なビルド時間が残る
  確かめ方: `scripts/tests/docs-only-changes.test.sh` が docs 系パスだけの入力で `skip=true` を返すこと、および workflow の lint・test の cargo 系ステップに skip 条件があることを yq で確かめる
- 失敗の筋: 判定が順アプローチや広すぎる一致になり、`crates/`・`Cargo.toml`・`scripts/`・`.github/` などを含む PR を誤ってスキップし、Rust の検査が抜ける
  確かめ方: 同テストでコード・構成パスを含む入力が `skip=false` になること、未知パスでも false に倒れること
- 失敗の筋: リネームや削除で古いパスを見落とし、Rust のコードを消す・移す変更を docs 系だけと誤認する
  確かめ方: 一時 git リポジトリでリネーム・削除を作り、`git diff --name-status -z` ベースの判定が false になることを確かめる
- 失敗の筋: pull_request 以外（main・trunk-merge/** への push、手動実行）でもスキップが効き、キューや main の検証が抜ける
  確かめ方: 同テストで event が `push`・`workflow_dispatch` のときに docs 系だけでも `skip=false` になること
- 失敗の筋: ジョブ全体を skipped にすると、公式ドキュメントどおり needs 先も skipped になり、必須チェック `mise run verify` が成功で返らない
  確かめ方: workflow を静的に読み、lint・test のジョブ自体は起動したまま cargo 系ステップだけを条件で抜けること、verify 集約ジョブの `needs` と `if: always()` を `scripts/tests/verify-trigger.test.sh` で確かめる
- 失敗の筋: skip 条件が付いていない cargo 系ステップが残り、docs 系だけの PR でコンパイルが走る
  確かめ方: `scripts/tests/verify-trigger.test.sh` で lint・test の mise 導入・依存取得・検証・アップロードの各ステップに docs-only 判定の条件があることを確かめる
- 失敗の筋: どのパスが docs 系かの規則がスクリプトと `docs/dev-environment.md` で食い違い、運用者が逆アプローチを読み取れない
  確かめ方: 確認の手順の条件として、実装後に `docs/dev-environment.md` の該当節と `scripts/ci-docs-only-changes` のパターンを PR 本文に引用してレビューする（wording pin のテストには置き換えない）

## 実装者メモ（round 1）

対象 head: c42878e3361f9ae94eebced2e38e6c51de0b866f

1. 詰まった箇所: `.github/workflows/verify.yml`: ジョブ全体を skipped にすると公式仕様どおり `needs` 先も skipped になるため、ジョブは起動してステップ内で分岐する配置を選んだ。Trunk upload の条件式を変えたとき、既存の `trunk-nextest-upload.test.sh` の pin 更新が漏れて verify が失敗した
2. 曖昧だった文: 「カバレッジ（octocov）ジョブは、PR で走る構成であるあいだは同じ判定でスキップする」（Issue #1038「背景・前提」）
3. 仮定と解釈: coverage は #1035 後の main 限定なので今回は判定配線を持たせず、PR で走る構成に戻すときだけ同じ判定を足すと解釈した。lint/test では cargo コンパイルだけを省き、fmt/toolchain/hk/script-test は残す解釈を選んだ。判定 script は再署名で残せるよう executable bit を付けず、workflow から `bash` で起動する解釈を選んだ
4. 足りなかった情報・検証手段: docs-only の実 run は workflow を main に入れないと作れないため、PR マージ後のテスト用 PR が必要。ローカルでは `/tmp` の所有者が verify-run の安全条件を満たさず、`TMPDIR=/dev/shm/pelway-tmp-hatai` で全件実行した
5. 改善案: `.agents/skills/write-issue/SKILL.md`の「受け入れ条件の書き方」に「CI の挙動を変える Issue では、検証用 PR を本 PR のマージ前に作れるかを書く」を足す

使ったスキル: `.agents/skills/implement-issue`
