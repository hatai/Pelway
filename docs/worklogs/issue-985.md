# Issue #985 の作業ログ
## 失敗の筋（実装前）
- 失敗の筋: 対象期間の PR が抜けたり、期間外の PR だけが出たりすると、週次集計の母集団がずれる
  確かめ方: `scripts/tests/review-extract.test.sh` で、期間内にレビューまたは QA がある PR だけを選ぶ fixture を実行する
- 失敗の筋: レビュー本文の `Reviewer:` 行や must-fix / nit / 別 Issue の項目を読み落とすと、担当別・指摘別の集計ができない
  確かめ方: 同じテストで、JSON の reviewer・rounds・findings・location・review_url を jq で固定する
- 失敗の筋: 後のラウンドの取り下げ・反論受入を見逃すと、誤検知の件数を引けない
  確かめ方: 同じテストで、後のラウンドの宣言行が前のラウンドの指摘の resolution に結び付く fixture を実行する
- 失敗の筋: API 応答の順序やページ順に出力が依存すると、同じ入力でも JSON が変わる
  確かめ方: 同じ fixture を 2 回実行した出力のバイト一致と、逆順に並べた入力でも同じ正規化順になることを確かめる
- 失敗の筋: QA コメントの作成者・1 行目・sha・run を読み違えると、合否を過大に合格へ寄せる
  確かめ方: 同じテストで `pelway-qa[bot]` の未編集の `QA: pass` だけを合格として読む fixture を実行する
## 失敗の筋（最終）
- 失敗の筋: 対象期間の PR の母集団がずれる
  確かめ方: `scripts/tests/review-extract.test.sh`（期間内に team review か有効な QA がある PR だけを選ぶ）
- 失敗の筋: reviewer・round・finding・location・review URL・QA を読み落とす、旧書式のエスケープ改行を読めない、または欠損を黙って空にする
  確かめ方: 同じテスト（JSON の形、unknown、欠けた URL、QA none、round 推定を jq で固定）
- 失敗の筋: `- なし` を指摘として数える、または後のラウンドの撤回・反論受入を見逃す
  確かめ方: 同じテスト（none marker、withdrawn、rebuttal_accepted、無関係な指摘の非解消を固定）
- 失敗の筋: API 応答順や実行順に出力が依存する
  確かめ方: 同じテスト（2 回実行のバイト一致、逆順 fixture の一致）
- 失敗の筋: 実データの量で止まる、または過去4週分を読めない
  確かめ方: `python3 -I scripts/review-extract --start 2026-11-04 --end 2026-12-02 --jobs 16` を実行し、JSON の PR・review・finding 件数を確認する
## 実装者メモ（round 1）
対象 head: 59d2bdf2a4d4368b96b4614741bacfaee3aae0e8
1. 詰まった箇所: 手順 4: 実データでは `## must-fix` / `## nit` に書式どおりの `なし` ではなく `- なし` が多く、古い本文は改行が `\n` の文字列で、初版は両方を読み違えた
2. 曖昧だった文: 「後のラウンドでの取り下げ・反論受入の有無」（Issue #985「受け入れ条件」）
3. 仮定と解釈: Issue #793 が未完了で撤回・反論受入の正本の書式が無いため、`- <location> 撤回:`・`- <location> 反論受入:` の明示行だけを解釈し、無い既存レビューを推測で解釈しない。round は未編集の round summary の時刻で区切り、無い PR では head の順で推定する
4. 足りなかった情報・検証手段: 撤回・反論受入の実例が無く、判定は fixture でだけ確かめられた。過去4週の実データでは API の瞬断があり、再試行を入れる前は 1 回失敗した
5. 改善案: `.agents/skills/review-pr/SKILL.md`の「4. 投稿する」に「前回の指摘の撤回・反論受入は `- <file>:<line> 撤回: <根拠>` または `- <file>:<line> 反論受入: <根拠>` の行で書く」
使ったスキル: implement-issue
## 失敗の筋（round 2 の最終）
- 失敗の筋: 期間内に team review か有効な QA がある PR の母集団がずれる
  確かめ方: `scripts/tests/review-extract.test.sh`（QA だけの PR、期間外 PR、一覧の重複を固定）
- 失敗の筋: reviewer・round・finding・location・review URL・QA、escaped-newline/unicode の旧本文を読み落とす
  確かめ方: 同じテスト（summary-interval、after-last-summary、inferred-head、日本語と絵文字の復元を固定）
- 失敗の筋: `- なし` を指摘として数える、別担当や一意でない指摘を撤回・反論受入として数える
  確かめ方: 同じテスト（none marker、同一 agent の解消、別 agent の非解消を固定）
- 失敗の筋: 同じ head を複数 round に数え、API 応答順に出力が依存する
  確かめ方: 同じテスト（same head、2 回実行のバイト一致、逆順 fixture の一致）
- 失敗の筋: 実データの量で止まる、または過去4週分を読めない
  確かめ方: `python3 -I scripts/review-extract --start 2026-11-04 --end 2026-12-02 --jobs 16` の exit と件数を確認する
## 実装者メモ（round 2）
対象 head: ce76ccbb88101793031a27708d2cf03500c5e6f9
1. 詰まった箇所: 手順 9: Codex は同じ head を 1 round に寄せることを求め、Claude は反論受入が同じ head で起きることを前提に summary 経路の試験を求め、fixture の作り方が張り合った
2. 曖昧だった文: 「後のラウンドでの取り下げ・反論受入の有無」（Issue #985「受け入れ条件」）
3. 仮定と解釈: 同じ head は command-team の「同じ head は 1 ラウンドに数える」に従う。撤回・反論受入は同じ `agent` の宣言だけとし、model/effort の変化は同一担当のまま、同じ location の指摘が一意でないときは解消しない
4. 足りなかった情報・検証手段: 撤回・反論受入の実例は依然なく、同一担当判定と一意性は fixture の確認にとどまる
5. 改善案: `.agents/skills/review-pr/SKILL.md`の撤回・反論受入の書式に「前の指摘を特定できる file:line を書く。同じ file:line に複数の指摘があるときは対象を別行で示す」を足す
使ったスキル: implement-issue
## 失敗の筋の見直し（round 3）
- 追加: 宣言より後に出た同じ位置の指摘で確定した解消が消える／先行候補が複数でも結び付く。確かめ方: 同じテスト（宣言後の同位置指摘で解消が残る、先行 2 件で解消しない）
- 追加: 孤立サロゲートで書き出し全体が止まる、PR 一覧の重複行で期間判定を誤る、unknown 担当の宣言で解消される、区間をまたぐ同じ head が別 round に割れる。確かめ方: 同じテスト（各 fixture を固定）
## 失敗の筋（round 3 の最終）
- 失敗の筋: 宣言より後の同じ位置の指摘で確定した解消が消える、先行候補が複数なのに結び付く、unknown 担当の宣言で解消される
  確かめ方: `scripts/tests/review-extract.test.sh`（宣言後の同位置指摘で解消が残る、先行 2 件で解消しない、unknown の宣言で解消しない）
- 失敗の筋: 孤立サロゲートで書き出しが止まる、PR 一覧の重複行で期間判定と回数を誤る、区間をまたぐ同じ head が別 round に割れる
  確かめ方: 同じテスト（孤立サロゲートの保持、重複行の 1 回出力、区間をまたぐ同じ head の畳み込み）
## 実装者メモ（round 3）
対象 head: 22f5deb536f2bb9a68006631ba56f0d2fae9094c
1. 詰まった箇所: テスト: bash の case パターンで `&` が制御演算子となり、エンドポイントの対応表の圧縮が構文エラーになった
2. 曖昧だった文: 「宣言ごとに、宣言したレビューの round より前の round にある同じ担当の指摘だけを候補にし、候補がちょうど 1 件のときだけ結び付ける」（PR #990 claude round 2 の must-fix）
3. 仮定と解釈: 同じレビュー内の宣言は同じ round の指摘に結び付けず、宣言より前の round だけを候補にする。重複行は updated_at の最新を正とし、入力順に依存しない
4. 足りなかった情報・検証手段: `after-last-summary` の印と round 畳み込みの関係は実例が無く、docstring の明記と fixture の確認にとどまる
5. 改善案: `.agents/skills/implement-issue/SKILL.md`の手順 9 に「round の結果への対応ごとに、その round のラウンドサマリーを忘れず投稿する」を足す
使ったスキル: implement-issue
## 失敗の筋の見直し（round 4）
- 追加: 宣言より後に届いたレビューが同じ head の畳み込みで先行 round に入り、解消の照合に混入する。確かめ方: 同じテスト（遅着レビューでも解消が残り、遅着の指摘に解消が付かない）
## 実装者メモ（round 4）
対象 head: round 4 の修正コミット（PR 本文の sha を参照）
1. 詰まった箇所: なし（指摘の筋が fixture でそのまま再現できた）
2. 曖昧だった文: 「宣言より前のラウンドに属し、かつ宣言より前に投稿されたレビューに候補を絞ってください」（PR #990 codex round 3 の must-fix）
3. 仮定と解釈: 解消の照合は 2 round 続いた同じ種類の指摘のため、全経路に当たる決まりを「候補は宣言より前の round のレビューで、かつ宣言のレビューより前に投稿されたものに限る」（ラウンドは構造のフィルタ、投稿順は因果のフィルタ）と定めた
4. 足りなかった情報・検証手段: 宣言より後に届く遅着レビューの実例は無く、fixture の確認にとどまる
5. 改善案: なし
使ったスキル: implement-issue
## 失敗の筋の見直し（round 5）
- 追加: 正式書式の台帳を読めず解消が付かない、`[残る]` が位置になる。確かめ方: 同じテスト（台帳の解消、[残る] の位置、転記の重複なし、hatai 決定は解消にしない）
## 実装者メモ（round 5）
対象 head: round 5 の修正コミット（PR 本文の sha を参照）
1. 詰まった箇所: pr-size 収納のため fixture の圧縮を先行 2. 曖昧だった文: 撤回台帳の括弧内の語順 3. 仮定と解釈: `hatai の決定` は撤回・反論受入に数えない。転記される台帳の同じ行は重複計上しない 4. 足りなかった情報: 台帳の実例は無く fixture のみ 5. 改善案: なし
使ったスキル: implement-issue
