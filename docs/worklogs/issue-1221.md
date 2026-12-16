# Issue #1221 の作業ログ

## 失敗の筋

- 失敗の筋: `.github/workflows/` の runs-on に Checklane のラベルが 1 つでも残り、その job が「Set up runner」で落ちる。
  確かめ方: `git grep -n 'runs-on: checklane' -- .github/workflows` が何も出さない。
- 失敗の筋: runs-on 以外の行（ジョブ名・必須チェック名・needs・steps）が変わり、必須チェックが外れる。
  確かめ方: `git diff -U0` の変更行が runs-on の 18 行と `scripts/tests/verify-trigger.test.sh` の 1 行だけである。
- 失敗の筋: `scripts/tests/verify-trigger.test.sh` が script-test の runs-on を Checklane のラベルに固定していて、PR の verify が落ちる。
  確かめ方: `bash scripts/tests/verify-trigger.test.sh` が FAIL を出さずに exit 0。
- 失敗の筋: 戻すときにどの行がどのラベルだったか分からなくなる。
  確かめ方: PR 本文に変更前のラベル（2 vCPU 16 行・4 vCPU 2 行）の行番号つきの一覧がある。

## 経緯

- Checklane のクレジット切れ（2026-12-16 12:32 JST ごろから）への一時対応。hatai の指示（2026-12-16 13:11 JST・13:12 JST）。
- リポジトリ変数での切り替えはできない（runs-on が文字列で直接書かれている）。
- `.github/jactionlint.yaml` の self-hosted-runner のラベル一覧は、戻すときに要るので残した。
- `uses:` は変えていないので `actions.lock` の再生成は要らない。
