# Issue #802 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 調査文書が無い、または ADR 0008 で使う提供元ごとの行が足りず、受け入れ条件の表として読めない。
  確かめ方: `bash scripts/tests/byok-provider-terms-docs.test.sh`。`docs/research/byok-provider-terms.md` の存在と、Z.ai・OpenAI・Vertex AI を示す行を確かめる。
- 失敗の筋: 表の行に規約の出典 URL が無く、どの規約を読んだ可否か追えない。
  確かめ方: 同じテストで、表中の各行が少なくとも 1 つの `https://` URL を含むことを確かめる。
- 失敗の筋: `docs/research/README.md` の表に新しい文書への行が無く、索引から辿れない。
  確かめ方: 同じテストで README のリンクとタイトルを確かめる。
- 失敗の筋: 作業ログが無く、判断や未検証の扱いを後から追えない。
  確かめ方: 同じテストで `docs/worklogs/issue-802.md` の存在を確かめる。

## 失敗の筋（最終）

- 失敗の筋: 調査文書が無い、または ADR 0008 で使う提供元ごとの行が足りず、受け入れ条件の表として読めない。
  確かめ方: `bash scripts/tests/byok-provider-terms-docs.test.sh`。`docs/research/byok-provider-terms.md` の存在と、Z.ai・OpenAI・Vertex AI を示す行を確かめる。
- 失敗の筋: 表の行に規約の出典 URL が無く、どの規約を読んだ可否か追えない。
  確かめ方: 同じテストで、表中の各行が少なくとも 1 つの `https://` URL を含むことを確かめる。
- 失敗の筋: `docs/research/README.md` の表に新しい文書への行が無く、索引から辿れない。
  確かめ方: 同じテストで README のリンクとタイトルを確かめる。
- 失敗の筋: 作業ログが無く、判断や未検証の扱いを後から追えない。
  確かめ方: 同じテストで `docs/worklogs/issue-802.md` の存在を確かめる。
- 外した筋: 規約文の解釈そのものをテストで判定する筋。自然言語の意味は決定的な検査で判定せず、表に出典 URL を付けてレビューで読み合わせる方式を選んだ。
