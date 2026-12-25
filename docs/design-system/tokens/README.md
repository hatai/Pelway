# design-system tokens

Claude Design の書き出しと、その照合に使った検査ツール・結果の置き場。トークン値の正本は `pelway.tokens.json`。

## ファイル

| ファイル | 内容 |
|---|---|
| `pelway.tokens.json` | トークン正本（DTCG 形式）。版は `1.2.0`。Claude Design round3（`claude-design-export-round3-2026-11-09`）の書き出しに、r11〜r13 の寸法とトークンを足したもの。`crates/pelway-client-ui/tokens/pelway.tokens.json` はこのファイルのバイト単位の写しで、バイト列の一致を `crates/pelway-client-ui/tests/theme_tokens.rs` が検査する |
| `contrast-pairs.json` | コントラスト検査の対象ペア（fg / bg / theme / kind）。kind は decorative・known-exception・retarget-text |
| `expected-values.json` | 検査ツールが期待する値（`meta.round` は 2） |
| `check-result.json` | round2 書き出し（`claude-design-export-round2-2026-11-09`）の検査結果。`ok: true` |
| `check-v4-result.json` | round3 書き出し（`claude-design-export-round3-2026-11-09`）の検査結果。`ok: true`。標準ダークの known-exception の照合結果を含む |
| `tools/check_export_v3.py` | 書き出し照合ツール v3（Round2 拡張: contrast-pairs の kind、個人名禁止、Round2 追加トークン） |

## トークンの出どころ

- 出どころは Claude Design の round2・round3（2026-11-09）。`contrast-pairs.json` は round3 時点の内容。`pelway.tokens.json` は round3 の書き出しから、AI の呼称の説明文を直し、r11〜r13 の 48 個（切り替え列・情報パネル・ブレークポイント・重なり順・動きなど）を足した版 `1.2.0` で、`docs/design/brief-2026-11-10/PATHMAP.md` が記録する round3 書き出しの sha256（`4f523ce1…`）とは一致しない。足したトークンの色はすべて既存の色への参照で、新しい色の値はない。
- テーマは 4 つ（light / dark / light-high-contrast / dark-high-contrast）。`pelway.tokens.json` の色トークンは各テーマ 67 キー、`$value` は 562 件（`check-result.json` は足す前の 62 キー・514 件の記録）。
- ブランドのアクセントは `#2B36FF`。`#2B37FF` は誤りで、検査ツールはトークン内への混入を失敗として扱う。

## 生成 CSS に出るもの

`client/packages/tokens` は正本の全トークンを CSS 変数に写す。正本の説明と違う出方をするものがある。

- `breakpoint`: 正本の説明は「ビルド時の定数として出す」だが、今の生成器は `:root` に `--pw-bp-*` として出す。メディアクエリの条件では `var()` を使えないため、`@media` には書けない。
- `motion.panel` の `reducedMotion`: 生成 CSS には出ない。動きを減らす設定のときに 0 秒にする指定は、使う側で書く。

トークンの値で表せない部品の決まり（トースト・Geist の配信）は [`../components.md`](../components.md) にある。

## check_export_v3.py の実行方法

```sh
python3 docs/design-system/tokens/tools/check_export_v3.py /path/to/pelway.tokens.json
```

- `contrast-pairs.json` は tokens ファイルと同じディレクトリから自動探索する。
- 期待値は `tools/` の親ディレクトリの `expected-values.json` を読む（この配置では `docs/design-system/tokens/expected-values.json`）。
- 第 2 引数にパスを渡すと個人名検査の対象に追加できる。`tokens/` 直下に `design-system.md` があればそれも検査する。
- 終了コードは検査に通れば 0、失敗なら 1。結果は JSON で標準出力に出る。

### このリポジトリではそのまま実行できない

ツールは元の作業環境（`/workspace/pelway-design-system`）にあった補助ファイルに依存しており、それらはこのリポジトリに取り込んでいない。

- `check_export_v2.py`: `docs/design-system/claude-design-fix-instructions-2026-11-09/tools/` を相対パスで参照する
- `wcag.py`: `/workspace/pelway-design-system/ui-pro-review/tools` を絶対パスで参照する

このため現状は `python3` で実行すると `ModuleNotFoundError: No module named 'wcag'` で止まる。`check-result.json`・`check-v4-result.json` は当時の実行結果の記録。再検査が必要になったら、補助ファイルをこのリポジトリに取り込むか、ツールをこの配置で動くように直す。
