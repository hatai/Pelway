# Issue #756 の作業ログ

- 規則の選び方: `packages/ui` に先にあった `no-restricted-syntax` のセレクタを `packages/core` と renderer にも使った。`no-restricted-imports` は `import()` と `require` を見ない。
- 許すものを並べる形: 拒むものを並べると、`` import(`electron`) `` のように文字列リテラルでない指定が抜ける。
- renderer の相対パス: `packages/ui` と違い、自分の包みの名前で読み直せないので、`..` は許し、`main`・`preload` という名前の部分を含むパスだけを拒む。そのため、renderer の中に同じ名前のフォルダやファイルを作ると、それも import できない。
- `@pelway/i18n`: 今の renderer が直接読んでいるので許し、ADR 0014 の依存の向きに書き足した。
- 試験のファイル（`*.test.ts`・`*.test.tsx`）: 偽のサーバーや試験の道具を読むので、製品コードとは別に、許すものを広げた規則を置いた。
