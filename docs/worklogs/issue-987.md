# Issue #987 の作業ログ
## 失敗の筋（実装前）
- 失敗の筋: 直近4週の同じ分類＋根本原因パターンが3件以上あるのに候補 Issue が立たない、または閾値未満で立つ。確かめ方: `scripts/tests/review-improvement.test.sh` で3件作成・2件非作成を確かめる。
- 失敗の筋: 候補 Issue に一次記録・対象スキルが欠ける、`ready-for-agent` が付く、open/closed の既存候補と重複する。確かめ方: 同テストで fake GitHub API の作成 JSON・追記・closed candidate の非重複を確かめる。
- 失敗の筋: マージ後の効果測定が記録されない、二重記録される、本文中の `Closes` 引用だけで測定する、マージ当日の前後を暦日で誤る。確かめ方: 同テストで GraphQL のクローズ関係、マージ時刻境界、再実行 no-op を確かめる。
- 失敗の筋: worktree が変わると週次履歴を失い、投稿済み週の候補化・測定を再開できない。確かめ方: 同テストで Issue #1023 の機械記録だけを頼りに別 worktree 相当の入力から候補を再構成する。
- 失敗の筋: 引用文中の marker らしき文字列を機械印と誤認する。確かめ方: 同テストで引用中の evidence/measurement marker を無視することを確かめる。
- 失敗の筋: 候補化と測定の記録先・形式が command-team 手順4から参照できない。確かめ方: 同テストの文言 presence check と、レビュー担当が引用箇所を読む確認で確かめる（presence check は意味の保証ではない）。
## 失敗の筋（最終）
実装前の筋に加え、期間内で先に絞ってから escapee を重複排除する点、QA verdict の期間フラグを見る点を同テストで確かめる。数百件規模の週で週次機械記録・候補本文・証拠コメントが GitHub の 65,536 文字上限を超えないこと、分割した記録から同じ分類件数と証拠件数を復元できることも同テストで確かめる。archive 済み週を別 worktree で復元したあと、期間後の撤回で抽出結果が変わっても分類と指摘 id が同じなら `archive-conflict` にしないこと、分類が変われば失敗することも同テストで確かめる。part が途中までしか残っていない週を、撤回と分類差を含む別 worktree の入力から新しい hash の組として完成させ、完全な記録が 1 つだけ履歴になることを確かめる。閉じていない Issue 201 に測定コメントが付かず、予期しない測定コメントが無いことも最終状態で確かめる。
## 実装者メモ（round 1）
対象 head: 8f5367ee1f41b37aba63d6d3ceddef4c4a511bb5
1. 詰まった箇所: 手順6。最初の `mise run verify` はホームのディスク枯渇、次は mbx の壊れた共有 target で失敗した。`CARGO_TARGET_DIR=/tmp/pelway-target-987 TMPDIR=/dev/shm` で完走した。2. 曖昧だった文: 「前4週 vs 後4週の対象パターンの頻度と、ガードレール指標（QA 不合格・すり抜け件数）の変化が記録される。」
3. 仮定と解釈: round1 ではマージ日を後4週先頭に含めるとしたが、レビューで退けられ、round2 で実際のマージ時刻を境界にした。候補 Issue は未ふるい分けなので `ready-for-agent` を付けない。4. 足りなかった情報: 改訂 Issue に測定対象を機械が読める欄が無かったため `improvement-target` marker を足した。
5. 改善案: 根本原因パターンの slug を変えたときは改善 Issue の `improvement-target` も同じ slug にそろえる決まりを分類表に足すとよい。
使ったスキル: implement-issue、write-pull-request
## 実装者メモ（round 2）
対象 head: ec7868632434c13c6b5fe5942d4e71a8a51e45e1
1. 詰まった箇所: 手順8。worktree をまたぐ履歴の正本が無かったため、Issue #1023 の未編集 bot コメントに週次機械記録を残し、local の `.eval-workspace` は当該週の入力/cache に限定した。2. 曖昧だった文: 「投稿済みでも候補化・測定が未完了の週を再開できる」（レビュー指摘）
3. 仮定と解釈: 最初の `--apply` scan が履歴記録を投稿し、候補化は `--through` 以前の利用できる連続4週窓をすべて評価する。closed candidate の証拠だけでは再発とみなさず、closed な候補に記録されていない証拠が3件以上になったときだけ再起票する。4. 足りなかった情報: GitHub のクローズ関係は本文解析では取れないため GraphQL `closedByPullRequestsReferences` を使う。
5. 改善案: 週次機械記録は JSON を直接人が読む形なのでサイズが大きい。運用で Issue コメント上限に近づくなら、週次ダイジェスト本体の例示数を絞るか記録表現を見直す候補にする。verify は RUSTSEC-2026-0649/0650 のため serde_json 1.0.157 への更新が必要だった。
使ったスキル: implement-issue、receiving-code-review、write-pull-request
## 実装者メモ（round 3）
対象 head: c665ef8dae5e2b756f3d048b560f2f761690a9d9
1. 詰まった箇所: 手順6。最初に誤って worktree 内 target へ verify を書いて disk full になり、生成した build artifact だけを削除して `CARGO_TARGET_DIR=/tmp/pelway-target-987 TMPDIR=/dev/shm` に戻した。2. 曖昧だった文: 「マージ当日は UTC の暦日で期間を切るのではなく、実際のマージ時刻を境に前後へ分ける。」（docs/agents/command-team-details.md「候補化と効果測定の記録」）
3. 仮定と解釈: 前後4週の外端もマージ時刻±28×24時間とし、週次データの有無だけ UTC 日付で確かめる。保存済みの週はローカル再分類より Issue #1023 の記録を正本とし、digest 投稿前の archive だけが書き込みを確定する。4. 足りなかった情報・検証手段: 分類スレッドへ渡す過去分類は GitHub の正本から親が事前に cache する必要があった。`archive` の read-only sync、archive 後の部分 worktree、local 改変、境界時刻を fake GitHub API で確かめた。
5. 改善案: docs/agents/command-team-details.md の「レビュー指摘の週次ダイジェスト」に、機械記録だけ残って digest が無い週の再開手順を状態遷移図で足すとよい。
使ったスキル: implement-issue、receiving-code-review
## 実装者メモ（round 4）
対象 head: 0e45ff7a7a0aeb2f98117e2c6f7d0b93ffabf3ab
1. 詰まった箇所: 手順8。機械記録の cache には digest 再描画に足りない形へ正規化した extract しか入っていないため、extract は週の再抽出に任せ、分類だけを cache から戻す restore にした。2. 曖昧だった文: 「正規の extract.json と classification.json があるのに、それを W の入力として復元する手順が無い」（レビュー指摘）
3. 仮定と解釈: 抽出は固定された期間と GitHub の記録から再実行できるため、機械記録の正本は分類の再現を担保すればよい。復元は既存 classification.json を上書きせず、extract だけがある週に限る。4. 足りなかった情報・検証手段: 別 worktree 相当の extract-only 入力で archive が分類を復元すること、閉じていない Issue 201 に測定コメントが付かないことを fake GitHub API で確かめた。cache の symlink は実体パス確認と no-follow 書き込みで拒否する。
5. 改善案: 抽出結果が GitHub 側の編集で再現できなくなった場合の restore 失敗を、週次ダイジェストへ人が読める警告として出す運用を検討するとよい。
使ったスキル: implement-issue、receiving-code-review

## 実装者メモ（round 5）
対象 head: f3cb911732573a64014a2a490ce9c0e9ab36a0b8
1. 詰まった箇所: 手順9。round 4 のレビューで、週次機械記録・候補本文・証拠コメントが実際の数百件規模で GitHub の 65,536 文字上限を超えることと、archive-only 復元が期間後の撤回で再発的に `archive-conflict` になることが指摘された。2. 曖昧だった文: 「archived record wins」は抽出結果のどの部分までを固定するか。
3. 仮定と解釈: 一般則として、archive 済み履歴の正本は週の分類と分類対象の指摘 id であり、撤回・反論受理のように期間後に変わりうる抽出状態を混ぜて再判定しない。撤回後の抽出差は already-archived とし、分類または指摘 id の差だけを conflict にする。GitHub 投稿は 64,000 文字を内部予算として連番へ分け、週次記録は全部の part がそろったときだけ履歴にする。候補 Issue は本文に入る先頭分と残りの証拠コメントへ分け、長い引用は抜粋して一次記録へリンクする。4. 足りなかった情報・検証手段: 480 件の同一パターンを持つ 4 週で、各週記録の連番分割・cache 復元・候補本文/証拠コメントの上限と 480 件の evidence marker 完備を fake GitHub API で確かめた。撤回後抽出、symlink 週ディレクトリ拒否、既存の分類改変 conflict も同テストで確かめた。
5. 改善案: part の一部が人に編集されて信頼できる履歴が欠けたときの復旧は、現状は人手判断にエスカレーションするだけなので、監査用の再保存手順を別 Issue で検討するとよい。
使ったスキル: implement-issue、receiving-code-review

## 実装者メモ（round 6）
対象 head: ce623a6f40c43b1acca8007f06425524960c0734
1. 詰まった箇所: 手順9。round 5 のレビューで、part が途中までしか残らなかった週は内容が変わった再抽出と食い違い、別 worktree から完成させられないことが指摘された。2. 曖昧だった文: 「食い違う欠けた group があっても、新しい記録の組を最後まで保存できる形」
3. 仮定と解釈: 欠けた part 組は正本ではないため、同じ hash の組だけ補完し、hash が変わった再抽出では古い欠けた組を残したまま新しい hash の組を最後まで保存する。完全な組が同じ週に複数あるときだけ、分類と指摘 id で同一性を照合し、違えば履歴の競合として停止する。4. 足りなかった情報・検証手段: part 1 だけが残った週を、撤回と分類差を含む別 worktree の入力から完成させ、完全な hash 組が 1 つだけ履歴になることを fake GitHub API で確かめた。
5. 改善案: 完全な記録の同日再保存が増えたときにどちらを監査上の初回とみなすか、コメント ID を週次ログへ残す運用を検討するとよい。
使ったスキル: implement-issue、receiving-code-review
