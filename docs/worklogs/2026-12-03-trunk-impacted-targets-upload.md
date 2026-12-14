# Trunk Merge Queue の impacted targets upload

## 指示と逸脱

hatai の直接指示は「impacted targets を送る処理追加して」だった。既定では実装は Issue と implement-issue 手順に従うが、この作業は Issue を作らず直接指示で実装する。逸脱の範囲は、この impacted targets upload workflow の追加とその検証だけに限る。

## 設計

Trunk の公式手順に従い、`pull_request` workflow から `trunk-io/login` で GitHub Actions の OIDC token を短期の Trunk ログインに交換し、`trunk mergequeue upload-impacted-targets` を実行する。

impacted targets の値は `--all` にした。Pelway には Bazel や Nx のような依存関係を表す target graph が無く、top-level folder で分けると folder をまたぐ相互作用を持つ変更を独立に扱ってしまう。`--all` なら過小申告にはならない。代わりに Parallel mode の検査対象を絞る効果は無い。

checkout はしない。target を計算しないため不要で、PR のコードを実行しない workflow にできる。権限は `upload` ジョブの `id-token: write` だけに絞る。Trunk API token は使わない。

## 検証

実施した検証と結果は PR 本文に記載する。

## 追加: required statuses

PR #1017 で Trunk が required statuses を見つけられずテストを開始できなかったため、`.trunk/trunk.yaml` に `mise run verify` を登録し、`verify.yml` を `trunk-merge/**` への push に対応させた。coverage は `trunk-merge/**` では実行しない。
