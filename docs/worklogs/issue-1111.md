# Issue #1111 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 別リポジトリで抽出した週の input を現在の `--repo` の週次機械記録に保存する、または保存済みの分類を別リポジトリの抽出へ復元し、公開境界と週の帰属を崩す。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、extract の `repo` が `--repo` と違う週は archive の投稿も restore の classification 復元も行われないことを確かめる。
- 失敗の筋: digest ディレクトリの上位が symlink のときにパス文字列で読み書きし、検証した作業ディレクトリの外にあるファイルを読み込み、または書き換える。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、symlink した親経由の digest では分類が復元されず、エラーに symlink と出ることを確かめる。

## 失敗の筋（最終）

- 失敗の筋: 別リポジトリで抽出した週の input を現在の `--repo` の週次機械記録に保存する、または保存済みの分類を別リポジトリの抽出へ復元し、公開境界と週の帰属を崩す。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、extract の `repo` が `--repo` と違う週は archive の投稿も restore の classification 復元も行われないことを確かめる。
- 失敗の筋: digest ディレクトリの上位が symlink のときにパス文字列で読み書きし、検証した作業ディレクトリの外にあるファイルを読み込み、または書き換える。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、symlink した親経由の digest では分類が復元されず、エラーに symlink と出ることを確かめる。

## 実装者メモ（round 1）

対象 head: d9d59c9d2af1503d814a5bbda2792bfd1899bb97

1. 詰まった箇所: `scripts/review-improvement`: main の restore は cache を読む形のままで、親 PR の archived record 復元と outcomes が無い。round 5 の 2 件だけに絞り、cache を復元権威にする既存の意味はこの PR で変えなかった。
2. 曖昧だった文: 「digest・cache・week ディレクトリを検証したディレクトリ記述子で開き、その記述子を基点に JSON の読み取りと atomic 置換を行う extract パス固定」（Issue #1111 の改訂 split-plan）
3. 仮定と解釈: main では extract 自体を復元で書き換えないため、実際に行う JSON の読み取りと cache・classification の書き込みをすべてディレクトリ記述子基点にすると置いた。extraction-only の週を含め、どれか 1 週でも `repo` が違えば投稿前に止めると解釈した。
4. 足りなかった情報・検証手段: 親 PR の outcomes 復元と競合したときの最終形は、親マージ後に main を取り込むまで確かめられない。Draft 中は GitHub の必須チェックが走らず、ローカル verify が検証根拠になる。
5. 改善案: `docs/agents/implement-issue-details.md` の「積み上げ PR」に「main 基準の security 子 PR では、親 PR が直す既存の問題を子 PR で直さず、親マージ後の競合解決で統合する」と足す。

使ったスキル: implement-issue, write-pull-request
