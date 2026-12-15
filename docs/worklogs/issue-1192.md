# Issue #1192 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 対象 3 ファイルの少なくとも 1 つに U+200B が残り、Renovate の警告が再発する
  確かめ方: `grep -rlP '\x'{200b} .agents/skills/rust-code-navigator/SKILL.md .agents/skills/rust-refactor-helper/SKILL.md .agents/skills/rust-trait-explorer/SKILL.md` を実行し、実装前は対象 3 ファイルが出力されること、実装後は出力が空で終了コード 1 になることを確かめる。shell は quote の境を消して連結するため、この pattern はバックスラッシュ 1 個と x{200b} の並びになり、U+200B を探す
- 失敗の筋: 対象外のファイルに U+200B が残り、repo 全体の警告が残る
  確かめ方: `grep -rlP --exclude-dir=.git --binary-files=without-match '\x'{200b} .` を実行し、実装前は対象 3 ファイルだけが出力されること、実装後は出力が空で終了コード 1 になることを確かめる。shell は quote の境を消して連結するため、この pattern はバックスラッシュ 1 個と x{200b} の並びになり、U+200B を探す。Issue 本文どおりの pattern は `pat='\\'; pat="${pat}x{200b}"; grep -rlP "$pat" .` の形で組み立てたとき ASCII のバックスラッシュ+x{200b} を探す検査であり、U+200B の検査とは分けて記録する
- 失敗の筋: ZWSP 以外の文字・改行・並び順を変えてしまい、スキルの意味や表示が変わる
  確かめ方: 実装前後の対象 3 ファイルを U+200B 除去後の正規化バイト列で比較し、差分が U+200B の削除だけであることを確かめる。あわせて PR の diff を目視で確認する
- 失敗の筋: ファイル変更によって既存の検証が壊れる
  確かめ方: 実装ブランチで `mise run verify` を実行し、終了コード 0 と最後の要約を確かめる

## 実装者メモ（round 1）

対象 head: 32947b88cd64ad0b068b2bd6fa983de5a478ec3f

1. 詰まった箇所: 手順 6: `mise run verify` が `/home/hatai/.bun/install/cache/` への書き込みで EROFS になり、`BUN_INSTALL_CACHE_DIR` を worktree 内に向けた。sandbox 内の `/tmp` の所有者が root ではなく `verify-run.test.sh` の安全検査に失敗したため、`TMPDIR` を `/dev/shm` 下に向けて再実行した
2. 曖昧だった文: 「差分が ZWSP 除去だけであること」（Issue #1192「受け入れ条件」）。実行コマンドの pattern は二重に escape されているため、意図した U+200B の検査（バックスラッシュ 1 個）と、Issue 本文どおりの ASCII のバックスラッシュ+x{200b} を探す検査（バックスラッシュ 2 個）を区別して実行した。このメモでは Issue 本文どおりの検索がメモ自身に一致しないよう、U+200B の pattern は shell の文字列連結で、ASCII 側は変数の連結で書く
3. 仮定と解釈: 「差分」は対象 3 ファイルの内容差分と解釈し、運用記録 `docs/worklogs/issue-1192.md` は対象外とした。恒久的なテストファイルを足す解釈は条件 2 と衝突するため選ばなかった。repo 全体の検査は、依存導入でできた無視対象の `node_modules` や cache を含まない、コミットした木の清浄な展開で確かめる解釈にした（依存そのものに U+200B を含む上游ファイルがあり、Renovate が見るリポジトリ内容ではないため）
4. 足りなかった情報・検証手段: ZWSP だけの除去を確かめる既存コマンドが無かったため、`origin/main` の各ファイルから U+200B を除いたバイト列と現行ファイルを比較する Python 検査を使った
5. 改善案: `.agents/skills/write-issue/SKILL.md` の「受け入れ条件の書き方」に「差分限定の条件では運用記録などの対象外ファイルを明示する」を足す

使ったスキル: `.agents/skills/implement-issue`, `.agents/skills/diagnosing-bugs`, `.agents/skills/write-pull-request`, `.agents/skills/command-team`

## 失敗の筋（最終）

- 失敗の筋: 対象 3 ファイルの少なくとも 1 つに U+200B が残り、Renovate の警告が再発する
  確かめ方: `grep -rlP '\x'{200b} .agents/skills/rust-code-navigator/SKILL.md .agents/skills/rust-refactor-helper/SKILL.md .agents/skills/rust-trait-explorer/SKILL.md` を実行し、出力が空で終了コード 1 になることを確かめる。shell は quote の境を消して連結するため、この pattern はバックスラッシュ 1 個と x{200b} の並びになり、U+200B を探す
- 失敗の筋: 対象外のファイルに U+200B が残り、repo 全体の警告が残る
  確かめ方: `grep -rlP --exclude-dir=.git --binary-files=without-match '\x'{200b} .` を実行し、出力が空で終了コード 1 になることを確かめる。shell は quote の境を消して連結するため、この pattern はバックスラッシュ 1 個と x{200b} の並びになり、U+200B を探す。Issue 本文どおりの pattern は `pat='\\'; pat="${pat}x{200b}"; grep -rlP "$pat" .` の形で組み立てたとき ASCII のバックスラッシュ+x{200b} を探す検査であり、U+200B の検査とは分けて記録する
- 失敗の筋: ZWSP 以外の文字・改行・並び順を変えてしまい、スキルの意味や表示が変わる
  確かめ方: `origin/main` の対象 3 ファイルから U+200B だけを除いたバイト列と現行ファイルを比較し、3 件とも一致することを確かめる。あわせて PR の diff を目視で確認する
- 失敗の筋: ファイル変更によって既存の検証が壊れる
  確かめ方: 実装ブランチで `BUN_INSTALL_CACHE_DIR=<worktree 内の cache> TMPDIR=/dev/shm/pelway-1192-tmp mise run verify` を実行し、終了コード 0 と最後の要約を確かめる
