# verify-pelway の証拠形式（骨格）

証拠は、実装担当の記憶や口頭報告ではなく、第三者が同じ head SHA と照合できるファイルとして残す。証拠は読みやすさより先に、境界・時系列・所有・完全性が分かることを優先する。

## 置き場

run ごとの証拠の既定の置き場は、共有 git dir（`git rev-parse --git-common-dir`）の `pelway/evidence/` の下に置く。現行 `verify-run` は `--evidence-root` で別の置き場に変えられる。別の置き場は絶対パスで指定し、共有 git dir の中なら許し、それ以外では worktree 内を拒否する。

```text
pelway/evidence/<label>-<sha>/<run-id>/
```

- 原則として worktree 内には置かない。worktree cleanup で消えないようにするためである。現行 `verify-run` は共有 git dir の中をこの原則の例外として許す。将来の surface でも共有 git dir の `worktrees/<id>/`（worktree metadata）の下には置かない。worktree metadata は worktree の除去や prune で消える。
- `<label>` は検証対象を短く表す。例: `mvp`、`client-ui`。
- `<sha>` は対象 checkout の head SHA の全桁で、run-id は時刻・pid・乱数などで一意にする。
- evidence dir は `chmod 700` と同程度に制限し、token・cookie・secret を書かない。

## 共通で必須のファイル

現行 `verify-run` が使う名前を残し、将来の surface も同じ意味で使う。表の「内容」は、現行実装が記録しているものか、将来の surface または証拠を読む側が満たす要件かを分けて書く。分けのない行は、現行と同じ意味を将来も使う契約である。

| path | 内容 |
|---|---|
| `summary.txt` | run-id、対象 SHA、dirty/allow-dirty、feature、検証項目ごとの `PASS` / `FAIL`（`SKIP` を導入した場合は `SKIP` も）、全体 verdict。 |
| `steps/` | 操作ごとの要求と応答。backend は現行どおり `<nn>-<name>.req` / `.resp`。client-ui の操作は `ui/actions.jsonl` に対応付ける。 |
| `env-check.txt` | 現行: 起動対象の PID、実行ファイル、listen endpoint、環境の照合結果。将来の surface では、起動引数の照合結果も同じファイルに記録する。 |
| `tools.txt` | 使った実行ファイルの種類と version。 |
| `build.json` / `build.log` | build 対象、artifact、compiler の結果。client build で JSON が無い場合は、同等の artifact 記録と log に読み替える。 |
| `network.txt` | 現行: `ss` で取得した TCP/UDP の socket snapshot のうち、この run の PID または待ち受け address に関係する行と、取得失敗や検査失敗の印を残す。`network_check` の集計処理まで進み、集計行の書き込みに成功した場合は最後の集計行を残す。開いているファイルの検査、`ss` の inode 突き合わせ、種類を確かめられないソケットの検出で先に失敗した場合は、それまでに書いた観測行を残したまま失敗の印を足し、集計行を書かずに戻る。集計処理まで進んでも、集計行の書き込みに失敗すればネットワークの検査は FAIL になる。`network_check` まで進まずに止まった run では、集計行、`network_check` の失敗の印、`summary.txt` のネットワーク判定行は無く、最初の HTTP 要求の前に止まった run では `network.txt` 自体も無い。スナップショットの間や観測区間外、TCP/UDP 以外の通信が未検証であることは `summary.txt` の PASS の判定行に書く。FAIL の判定行は `network.txt` と `proc-fd.txt` を指すだけで、この注記を繰り返さない。将来の surface では、観測区間、対象 process/address/protocol、取得方式、欠測の有無を `network.txt` に書き、その範囲内で検出した listen/connect/非 loopback を判定する。範囲外の通信は未検証と書く。 |
| `proc-fd.txt` | run が所有した process/fd/socket の一覧と許可範囲の確認。 |
| `server.stdout` / `server.stderr` | 起動対象の出力。client-ui では `ui/app.log` に対応付ける。 |
| `cleanup.txt` | cleanup の操作と結果。残存物があれば FAIL として扱う根拠。 |
| `SHA256SUMS` | 現行: cleanup 後の証拠ファイル一覧と各ファイルの checksum を作り、一覧にある各ファイルの checksum を照合し、一覧自体のハッシュを run の報告に `evidence_sha256` として出す。証拠を読む側または将来の surface の検証では、一覧と実ファイル集合を照合し、一覧自体のハッシュを run の報告に残した `evidence_sha256` と照合する。不一致または照合不能は FAIL にする。 |

現行 backend では、上のほかに `survivors-before.txt` / `survivors-after.txt`、`pitchfork-before.txt` / `pitchfork-after.txt`、`demo-check.txt` が入る。これらは常駐プロセスを殺していないことと、証拠に secret/canary が紛れていないことの証拠なので、client-ui にも同じ考え方で引き継ぐ。

## surface ごとの追加証拠

### backend

既存 `verify-run` の形式を変えない。HTTP では `.req` に request line・送信 header・伏せた本文、`.resp` に status 行と伏せた本文を残す。store の読み戻し、冪等キー、server log、demo-check の出力も残す。

### client-ui

UI 駆動を実装するときは、少なくとも次を足す。

```text
ui/
  actions.jsonl       # 入力・対象・待機条件・結果の時系列
  assertions.jsonl    # 観測条件・期待・実測・verdict
  screenshots/        # 失敗時と重要な確認点の PNG
  dom/                # 必要な観測点の serialized DOM/accessibility snapshot
  console.log         # renderer/main の console。error は FAIL の候補として扱う
  network.jsonl       # UI から見えた要求。secret と token は redaction する
  cdp.json            # CDP の host/port、target id、駆動実装の版。webSocketDebuggerUrl の path/token は書かない
  app.log             # Electron/main/preload のログ
```

- `network.jsonl` も観測区間・対象・取得方式・欠測を書き、その範囲の外の通信まで否定した判定にしない。
- screenshot は補助証拠であり、screenshot だけで PASS にしない。assertion には観測した構造や状態を書く。
- `Runtime.evaluate` や駆動実装の内部 API で state を書き換えた場合、その操作は action ではなく fixture/診断として記録し、PASS の根拠にしない。
- accessibility を確かめる場合は、role/name/state/focus/visibility の観測値を残す。実際の読み上げ音声を自動 PASS にしない。

## 記録ルール

1. **一項目一判定。** 1 行に複数の要件をまとめない。
2. **操作と最終状態を分ける。** 「送信できた」ではなく「送信後に一覧へ X が見える」まで残す。
3. **読み戻しを残す。** 書き込み成功応答だけでなく、公開境界または UI から再度読んだ結果を残す。
4. **失敗も証拠。** 例外や打ち切りで終わった場合も、ここまでの log、cleanup、checksum を残す。
5. **redaction。** token、cookie、password、secret file の中身は書かない。代わりに `<redacted>` と変数名を残す。
6. **完全性。** `SHA256SUMS` は cleanup 後に作る。現行の run は、一覧にある各ファイルの checksum を照合し、`SHA256SUMS` 自体のハッシュを `evidence_sha256` として報告に出す。証拠を読む側、または将来の surface の検証では、ファイル一覧と実ファイル集合を照合し、`SHA256SUMS` 自体のハッシュを run の報告に残した `evidence_sha256` と照合する。一覧・内容・報告値のどれかが合わない、または照合できない証拠は FAIL にする。run 完了後にファイルを編集した証拠は、checksum を更新して修復したことにせず、不正な証拠として扱う。

## 出力の読み方

- `PASS` は、その項目が必要な経路と最終状態まで確認できたことだけを意味する。
- `SKIP` は未評価である。理由は `references/skip-reporting.md` の形式で残す。現行 `verify-run` は `SKIP` を出さないので、導入するときは summary の形式と test を同じ PR で更新する。
- `FAIL` は 1 件でもあれば全体 PASS にしない。cleanup が失敗した場合も全体 PASS にしない。
