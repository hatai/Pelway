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

## 失敗の筋（round 2 の最終）

- 失敗の筋: 保存先リポジトリを切り替えたあと、現在の `--repo` の保存先 Issue に無い週の cache が残り、その分類を同じ週名の抽出へ復元する。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、cache にだけある別リポジトリの週が restore されないことを確かめる。
- 失敗の筋: digest と cache の親を別々に開くあいだに親が差し替わり、cache の書き込み先が digest と別の実ディレクトリになる。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、親の差し替えを差し込んでも digest と cache が同じ親に留まることと、所有者の書き込み権限の無い親を拒否することを確かめる。
- 失敗の筋: digest ディレクトリの中から `--digest-dir .` を渡すと、現在のディレクトリを開けずに candidates・measurements が止まる。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、digest ディレクトリに入って `--digest-dir .` の candidates が JSON を返すことを確かめる。

## 実装者メモ（round 2）

対象 head: 10cb15073dea3609fb130897f10d85ada98e08d6

1. 詰まった箇所: `scripts/review-improvement`: cache は毎回 archived record から書き直すが、現在の repo に無い週は残るため、restore を archived の週に限った。
2. 曖昧だった文: 「復元元を現在のリポジトリの保存先 Issue で確認できた記録に限定するなど、出所を照合してください。」（PR #1149 review 6299541474）
3. 仮定と解釈: restore 前に sync が archived 週の cache を書き直すので、cache の分類自体を再照合せず、archived に無い週を読まない形で出所を固定すると置いた。cache をやめて record を直接読む形は親 PR との統合を大きくするため選ばなかった。
4. 足りなかった情報・検証手段: 別利用者が親を入れ替える race は CLI の外から決定的に再現できず、`scripts/tests/patrol-state-update.test.sh` と同じく OS 呼び出しを差し替える fault injection で確かめた。
5. 改善案: `docs/agents/implement-issue-details.md`の「手順 6 の詳細」に「パス競合の fault injection は patrol-state-update.test.sh の import 形式を参照する」と足す。

使ったスキル: implement-issue, receiving-code-review, tdd（seam: `scripts/review-improvement` の CLI と検証済みディレクトリ記述子の境界）

## 失敗の筋の見直し（round 3）

- 失敗の筋: cache を経由した復元が、同じ親ディレクトリを共有する並行する別の保存先の run の cache 更新と重なり、現在の保存先 Issue で確認した記録と違う分類を同じ週名の抽出へ復元する。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、cache に別の保存先の分類が残る状態を再現し、復元内容が現在の保存先の記録と一致することを確かめる。
- 失敗の筋: `--digest-dir` に cache と同じ実ディレクトリを指定すると、cache 同期が入力の `extract.json` を縮約形で上書きし、`repo` を失った入力が次回の照合で拒否される。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、cache ディレクトリを digest として指定した run が入力を変えずに拒否されることを確かめる。
- 失敗の筋: 週名の形に一致するが暦上無効な名前の通常ファイルや空ディレクトリで `archive` が `ValueError` で止まり、`--apply` では GitHub への投稿後に途中停止する。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、無効な名前を置いても archive が終了コード 0 で有効な週を復元することを確かめる。

## 失敗の筋（round 3 の最終）

- 失敗の筋: cache を経由した復元が、同じ親ディレクトリを共有する並行する別の保存先の run の cache 更新と重なり、現在の保存先 Issue で確認した記録と違う分類を同じ週名の抽出へ復元する。
  確かめ方: `scripts/tests/review-improvement.test.sh` の `restore uses the verified record when the cache holds another state issue classification` で、cache に別の保存先の分類が残る状態を再現し、復元内容が現在の保存先の記録と一致することを確かめる。
- 失敗の筋: `--digest-dir` に cache と同じ実ディレクトリを指定すると、cache 同期が入力の `extract.json` を縮約形で上書きし、`repo` を失った入力が次回の照合で拒否される。
  確かめ方: `scripts/tests/review-improvement.test.sh` の `archive refuses a digest dir that is the cache dir` で、cache ディレクトリを digest として指定した run が入力を変えずに拒否されることを確かめる。
- 失敗の筋: 週名の形に一致するが暦上無効な名前の通常ファイルや空ディレクトリで `archive` が `ValueError` で止まり、`--apply` では GitHub への投稿後に途中停止する。
  確かめ方: `scripts/tests/review-improvement.test.sh` の `week-shaped names with invalid dates are skipped` で、無効な名前を置いても archive が終了コード 0 で有効な週を復元することを確かめる。

## 実装者メモ（round 3）

対象 head: fc8fe4cbf66b537f4b9547817bc569b7ee99dac3

1. 詰まった箇所: `scripts/review-improvement`: round 2 では sync の cache 書き直しで復元の出所が固定できると置いたが、同じ親を共有する別の保存先の run と cache 更新が重なりうるため、復元は検証済みの record の分類を直接使う形に変えた。
2. 曖昧だった文: 「両方の保存先に同じ週がある場合も、復元内容が現在の保存先の記録と一致することを確かめてください。」（PR #1149 review 6300404369）
3. 仮定と解釈: cache は週次分類の入力へ広げる読み取り専用の写しにとどめ、復元の権威ではないと置いた。単一の run では sync の書き直しで cache が記録と一致するため、欠陥は並行実行の重なりでのみ現れると解釈し、cache 更新を無効化する fault injection で確かめた。暦上無効な週名は入力の検証ではなく復元の探索側の問題と解釈し、検証済みの記録の週名で照合する形に変えた。
4. 足りなかった情報・検証手段: 実際の並行実行はタイミングに依存し決定的に再現できない。verify の木の印には untracked の `scripts/__pycache__` が入るため、push ゲートの前に消す必要があることを確認した。
5. 改善案: `docs/agents/implement-issue-details.md` の「手順 6 の詳細」に「verify の前に `python3 -m py_compile` などで `__pycache__` を作ったときは消してから verify する」と足す。

使ったスキル: implement-issue, receiving-code-review, tdd（seam: `scripts/review-improvement` の cache 更新と復元の境界）

## 失敗の筋の見直し（round 4）

- 失敗の筋: 初回の走査のあと復元の読み取りの前に抽出元が別リポジトリへ差し替わり、復元側の照合が無ければ別リポジトリの抽出へ分類を書き込む。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、走査後に抽出元を差し替える fault injection を行い、終了コードの失敗と分類を書き込まないことを確かめる。
- 失敗の筋: cache のルートや週ディレクトリが symlink だと、cache の書き込みが検証した作業ディレクトリの外へ出る。
  確かめ方: `scripts/tests/review-improvement.test.sh` で、cache のルートと週をそれぞれ symlink にして、拒否されることとリンク先が変わらないことを確かめる。

## 失敗の筋（round 4 の最終）

- 失敗の筋: 初回の走査のあと復元の読み取りの前に抽出元が別リポジトリへ差し替わり、復元側の照合が無ければ別リポジトリの抽出へ分類を書き込む。
  確かめ方: `scripts/tests/review-improvement.test.sh` の `restore rejects an extraction whose repo changes after the initial scan`。復元直前の照合を外す変異でこの試験が失敗することを確かめた。
- 失敗の筋: cache のルートや週ディレクトリが symlink だと、cache の書き込みが検証した作業ディレクトリの外へ出る。
  確かめ方: `scripts/tests/review-improvement.test.sh` の `archive rejects a symlinked cache root` と `archive rejects a symlinked cache week`。`open_child_dir` から `O_NOFOLLOW` を外す変異で両方の試験が失敗することを確かめた。

## 実装者メモ（round 4）

対象 head: 6bd97bd32f3be6a2ce38e43ed624d3631f2ae0c6

1. 詰まった箇所: `scripts/tests/review-improvement.test.sh`: 復元時の repository 照合は既存の試験が初回の走査で止まる形しか確かめておらず、復元側の照合が無くても通っていた。cache 開放の symlink 拒否も同じで、防御はあるが試験が支えていなかった。
2. 曖昧だった文: 「初回の走査後に復元対象の抽出元が変わる条件で、復元側が終了コードで失敗を返し、分類を書き込まないことを確かめてください。」（PR #1149 review 6301601578）
3. 仮定と解釈: 単一の run の内側で入力が変わる条件は並行する書き換えでのみ起きると解釈し、`load_weeks` を包む fault injection で走査後の差し替えを再現した。試験の追加が目的の指摘なので、変異検証で試験が防御を捉えることを確かめるまでを対応と置いた。
4. 足りなかった情報・検証手段: mutation testing の仕組みは repo に無く、防御を一時的に外して試験が落ちることを手で確かめる形にとどまる。
5. 改善案: `docs/agents/implement-issue-details.md` の「手順 6 の詳細」に「防御の試験を足す指摘では、防御を外す変異で試験が落ちることを確かめ、確かめたことを PR 本文に書く」と足す。

使ったスキル: implement-issue, receiving-code-review, tdd（seam: `scripts/review-improvement` の復元と cache 開放の境界）
