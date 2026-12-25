# 部品の決まり

トークンの値だけでは表せない、部品の作り方の決まり。値の正本は [`tokens/pelway.tokens.json`](tokens/pelway.tokens.json)。

## トースト

- 影を付けない。トースト用の影のトークンも足さない。

## Geist の配信

- Geist を自前で配る場合、`@font-face` の `unicode-range` は Google Fonts と同じ欧文の範囲にする。「〜」などの全角記号を Geist で描かないためである。
- `font-family` の並びは変えない。
