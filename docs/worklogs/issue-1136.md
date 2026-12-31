# Issue #1136 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: round を確定できないレビューを独立した head 単位としてだけ新規・継続に配分すると、実際には前後の round や round 1 に属する場合の平均差が列挙に入らず、大小関係を誤って確定する。
  確かめ方: `bash scripts/tests/owner-continuity-metric3-docs.test.sh` で、測定手順に前後 round への合算・番号の空きの独立 round・round 1 としての除外・置き方ごとの再計算があることを確かめる。
- 失敗の筋: 置き方の列挙を足しても、置き方ごとに agent の新規・継続判定と round の指摘件数をやり直さず、合算で変わる平均差を見落とす。
  確かめ方: 同じテストで「置き方ごとに新規・継続の判定と平均差をやり直す」手順があることを確かめ、下の数値例を再計算する。

## 受け入れ条件 2・3 の再計算

確定した新規 round R2 の新規 must-fix は 0 件、確定した継続 round R3 の新規 must-fix は 3 件、round を確定できないレビュー B の新規 must-fix は 4 件とする。B を R2 に合算すると、新規 round の件数列は `[4]`、継続 round の件数列は `[3]` で、平均差は `mean([4]) - mean([3]) = +1` になる。B を R3 に合算すると、新規 round の件数列は `[0]`、継続 round の件数列は `[7]` で、平均差は `mean([0]) - mean([7]) = -7` になる。前後の round への合算まで列挙に入れると平均差の正負が変わるため、比較結果は `判定不能` になる。

同じ例で B を独立した head 単位としてだけ配分すると、B を新規に配分したときは新規 `[0, 4]` の平均 2、継続 `[3]` の平均 3 で、平均差は `2 - 3 = -1` になる。B を継続に配分したときは新規 `[0]` の平均 0、継続 `[3, 4]` の平均 3.5 で、平均差は `0 - 3.5 = -3.5` になる。この 2 通りだけを列挙すると両方とも負なので「新規 < 継続」と確定できてしまうが、上の合算で +1 を取りうるため、その確定は誤りである。

再計算に使った Python は次のとおりで、exit=0 だった。

```python
def mean(xs):
    return sum(xs) / len(xs)

assert mean([4]) - mean([3]) == 1
assert mean([0]) - mean([7]) == -7
assert mean([0, 4]) - mean([3]) == -1
assert mean([0]) - mean([3, 4]) == -3.5
```

## 検証

- red 確認（実装前）: `bash scripts/tests/owner-continuity-metric3-docs.test.sh` は、固定する 5 語句が `docs/agents/command-team-details.md` に無い旨の FAIL を出し、exit=1 だった。
- green 確認（実装後）: 同じコマンドは `owner-continuity-metric3-docs: ok`、exit=0 だった。
- `mise run verify`: exit=0（targeted mode）。
- `mise run pr-size`: exit=0。値は PR 本文の最終検証に書く。

## 失敗の筋（最終）

- 失敗の筋: round を確定できないレビューを独立した head 単位としてだけ新規・継続に配分すると、実際には前後の round や round 1 に属する場合の平均差が列挙に入らず、大小関係を誤って確定する。
  確かめ方: `bash scripts/tests/owner-continuity-metric3-docs.test.sh`（exit=0）と、`docs/agents/command-team-details.md` の指標 3 にある全列挙の手順を読む。
- 失敗の筋: 置き方の列挙を足しても、置き方ごとに agent の新規・継続判定と round の指摘件数をやり直さず、合算で変わる平均差を見落とす。
  確かめ方: `bash scripts/tests/owner-continuity-metric3-docs.test.sh`（exit=0）と、上の再計算で +1・-7・-1・-3.5 を確かめる。
