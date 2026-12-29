# verify-pelway のスキップ報告

skip は「通った」の別名ではない。評価できなかったことを、理由・影響・最も近い代替証拠と一緒に残す記録である。skip を隠さず、required scope の skip を PASS に見せない。

## 記録形式

`summary.txt` では 1 項目 1 行にする。

```text
SKIP feature=<feature-id> surface=<backend|client-ui> item=<item-id> required=<yes|no> reason_class=<class> reason=<短い具体理由> closest=<代替証拠または none> followup=<issue|owner|none>
```

例:

```text
SKIP feature=client-ui surface=client-ui item=native-file-dialog required=no reason_class=driver-limit reason="Playwright Electron は OS のファイルダイアログを page target として観測できない" closest=manual-checklist followup=none
```

`ui/assertions.jsonl` や将来の machine-readable report を持つ場合も、同じ key を使う。

## `required` の意味

- `required=yes`: Issue の受け入れ条件、feature file の必須経路、または PR が合格と書く根拠に入っている項目。この項目に skip を記録した時点で、その required scope は未証明である。
- `required=no`: 補助観測、対象外 OS の確認、将来候補の面など、合格の根拠に入っていない項目。なぜ対象に含めたかは feature file か run の目的に書く。

`required` は実行時の都合で変えない。受け入れ条件に入っている項目を optional に下げることは、確かめ方を弱める変更である。

## `reason_class`

| class | 使うとき | 例 |
|---|---|---|
| `missing-feature` | 対象機能そのものが対象 head に無い | サーバー接続 UI が未結線 |
| `blocked-dependency` | 別 Issue/PR の未マージ機能に依存する | #1747 が無く、情報パネルで AI Bot の「作業中」を確かめられない |
| `missing-capability` | 実行環境に必要な capability が無い | macOS entitlement、Windows installer、実 GPU |
| `os-unsupported` | 対象 OS が feature の対象外 | Linux で Windows 専用の通知を確かめる |
| `driver-limit` | 駆動方式がその surface を観測できない | CDP の page target から OS ネイティブ menu が見えない |
| `environment` | 一時的または環境固有の不足 | 表示サーバーが無い、権限が無い、必要な OS アカウントが無い |
| `manual-only` | 人の感覚や実機判断が中心の確認 | 実際の読み上げの自然さ、IME 変換の見え方 |

`flaky` という class は作らない。不安定なら FAIL か調査対象であり、skip で逃がさない。

## PASS/FAIL との関係

- `SKIP` は PASS に数えない。
- required item が 1 件でも `SKIP` なら、その required scope は証明できていない。受け入れ条件の検証では全体を `FAIL` として扱う。
- optional item だけが `SKIP` のときは、required item がすべて `PASS` なら全体を `PASS` にできる。ただし `coverage=partial` と skip 行を summary に残す。
- `closest` は代替証拠の場所か、なぜ代替が無いかを示す。代替証拠があるから required skip を PASS に昇格させてはいけない。
- `followup` には、解消を追う Issue 番号か、人の判断が要る場合の owner を書く。恒久的に対象外なら `none` とし、理由に「対象外」と分かる根拠を書く。

## skip にしないもの

- assertion が期待と違った: `FAIL`
- 駆動実装が対象を見つけられず、対象が表示されているか不明: `FAIL` か調査
- timeout: まず `FAIL`。環境起因と証明できたときだけ `environment` で skip できる
- 実行時間が長い、壊れやすい、実装が難しい: skip の理由にしない。対象外にするなら Issue/ADR で範囲を決める

## 証拠を読むときに見る点

証拠を読む QA・実装担当は skip 行について、少なくとも次を確かめる。

1. `reason_class` と具体理由が一致している。
2. required scope の skip が PASS に畳まれていない。
3. skip が実装不足や flake の隠蔽になっていない。
4. 代替証拠が「最も近い」ものであり、同じ保証を装っていない。
