# Issue #904 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: mise-action を使う workflow の `version:` が、HTTP 618 をリトライしない v2026.12.0 未満の版（v2026.11.5）のままになっている
  確かめ方: `bash scripts/tests/mise-pin.test.sh` が、mise-action を使う各 workflow の `version:` について失敗すること（実装前は verify・nightly・security-scan・mise-bump の 4 つが失敗、rc=1）
- 失敗の筋: `version:` を上げても `Assert mise version` ステップが旧版を検証したままで、導入ステップの直後に落ちる
  確かめ方: `bash scripts/tests/mise-pin.test.sh` の前半（`version: v2026.12.0` と `grep -q "2026\.11\.5"` の組み合わせの一時 workflow で失敗すること）と後半（リポジトリの workflow で `version:` と Assert が一致すること）
- 失敗の筋: workflow どうしで版が食い違う（片方だけ上げる）
  確かめ方: 同テストの前半（`version:` が 2 つある一時 workflow で失敗すること）と後半（各 workflow の `version:` が 1 つであること）
- なし（理由: 受け入れ条件 1（切り分け結果）は切り分けコメント https://github.com/hatai/Pelway/issues/904#issuecomment-7337310604 に残っており、コードで確かめるものではない）
- なし（理由: 受け入れ条件 2〜4 は main に入った後の nightly の run で確かめるもので、この PR の差分では確かめられない）
