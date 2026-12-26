# Issue #748 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: ビルド基盤・テスト・React の併用の行のどれかに ADR 0014 へのリンクが無い、または注記が ADR の決定と違う内容を書く。
  確かめ方: `grep -n '0014-desktop-client-electron' docs/technical/v0.7/body/08-decisions-open.md` で 3 つの行に出ることと、ADR 0014 の「Web UI のフレームワーク」「運用の仕組み」の「決定」と PR 本文で突き合わせる。
- 失敗の筋: 注記のない 5 項目（記述方言・スタイリング・状態管理・UI バインディング・エージェント連携）や導入の文を書き換えてしまう。
  確かめ方: `git diff origin/main -- docs/technical/v0.7/body/08-decisions-open.md` の変更が 3 行だけであること。
- 失敗の筋: 注記のリンク先やアンカーが誤り、verify.py の相対リンク検査が失敗する。
  確かめ方: `python3 docs/technical/v0.7/verification/verify.py` が exit 0。
- 失敗の筋: 作業ログが無い。
  確かめ方: `test -f docs/worklogs/issue-748.md`。

## 結果

- 実装前は 3 行とも ADR 0014 へのリンクが無かった（`grep -c` が 2。A1・A2 の行のみ）。
- 3 行の末尾に ADR 0014 へのリンクと決定内容の注記を足した。ほかの行は変えていない。
- `verify.py` は exit 0。`relative-links.json` に 3 件、`static-checks.json` に件数と時刻が反映されたので、同じ PR に含める。
