---
status: accepted
---

# registrable domain の判定は Public Suffix List 同梱の `psl` crate で行い、自作しない

送信先の同一性判定（[技術仕様 v0.7 の 03](../technical/v0.7/body/03-ai-bot-runtime.md#ch03-outbound-destination)）で使う registrable domain（eTLD+1）と公開サフィックスの判定は、[Public Suffix List](https://publicsuffix.org/) を同梱する crate `psl` で行う。規則の表を自作したり、最後の 2 ラベルを取り出すだけで代用したりしない。

## 選定

| 項目 | 決定 |
| --- | --- |
| crate | [`psl`](https://crates.io/crates/psl)（[`addr-rs/psl`](https://github.com/addr-rs/psl)）。依存は `psl-types` だけの `no_std` 対応 crate で、使う関数は `psl::suffix` と `psl::domain` の 2 つ |
| 版 | `Cargo.toml` には `2.1` 系を書き、実際に使う版は `Cargo.lock` で固定する。選定時に確認した版は `2.1.284` |
| ライセンス | crates.io の表示は `MIT/Apache-2.0`、パッケージに入っている LICENSE ファイルは MIT のみ。同梱される Public Suffix List のデータは [MPL 2.0](https://publicsuffix.org/list/public_suffix_list.dat) |
| 区分 | ICANN 区分と PRIVATE 区分の両方。crate は両方を 1 つの表に持つ |
| リストの更新方式 | 同梱。crate の公開版ごとに `data/rules.txt` から生成した `src/list.rs` に焼き込まれ、実行時に取得しない。パッケージには build script が無いので、ビルド時の生成もない。リストを更新するときは crate の版を上げる |

## 比較した方式

- **`psl`（`addr-rs/psl`）**: 採用。MIT/Apache-2.0。リストをコードとして同梱し、依存が `psl-types` だけなので実行時の取得が要らず、リストの版は `Cargo.lock` で追跡できる。入出力がバイト列で、正規化の機能は無い（下の「確認した振る舞い」）。
- **`publicsuffix`（`rushmorem/publicsuffix`）**: 見送り。`psl` と同じ作者の別実装で MIT/Apache-2.0、`punycode`・`anycase` の feature を持つ。最新の公開版は 2.3.0 で、それ以降の公開が無い。同梱されるリストの更新が止まった版に固定されるため、セキュリティ境界に使う部品としては不適だと判断した。
- **`tld`（`ernestas-poskus/tld.rs`）**: 見送り。BSD-3-Clause。公開 API は TLD の一覧にあるかを返す `exist` だけで、一覧は Public Suffix List ではなく IANA の TLD 一覧から作られる。`co.jp` のような複数ラベルの公開サフィックス、例外規則（`!kobe.jp`）、PRIVATE 区分を判定できず、registrable domain を取り出す関数も無い。

## 確認した振る舞い

`psl 2.1.284` に対して次の入力を試し、結果を確かめた。

| 入力 | `psl::suffix` | `psl::domain` |
| --- | --- | --- |
| `example.com` | `com` | `example.com` |
| `a.b.example.co.jp` | `co.jp` | `example.co.jp` |
| `www.tokyo.jp` | `tokyo.jp` | `www.tokyo.jp` |
| `kobe.jp` | `jp` | `kobe.jp` |
| `a.github.io`、`b.github.io` | `github.io` | `a.github.io`、`b.github.io` |
| `example.compute.amazonaws.com` | `example.compute.amazonaws.com` | なし |
| `xn--wgv71a.jp` | `jp` | `xn--wgv71a.jp` |
| `EXAMPLE.COM.` | `COM.` | `EXAMPLE.COM.` |
| `127.0.0.1` | `1` | `0.1` |
| `foo.bar` | `bar` | `foo.bar` |

この結果から、crate に任せない部分を次に定める。

## 使い方の決まり

- **正規化は呼び出し前に行う**。crate は大文字小文字と末尾の点を正規化しない（`EXAMPLE.COM.` はそのまま返る）。技術仕様のとおり、小文字化、末尾の点の除去、国際化ドメイン名の ASCII 形への変換を済ませてから渡す。
- **IP アドレスは判定前に拒否する**。`127.0.0.1` に対して `0.1` を返す。IP アドレスを直接書いた URL は宛先として認めない規則を、crate に尋ねる前に適用する。
- **登録されていない TLD も 1 ラベルの公開サフィックスとして扱われる**。`foo.bar` の registrable domain は `foo.bar` になる。リストの既定規則（`*`）による動作で、未知の TLD を新規の宛先として扱うことと矛盾しないが、リストに載っているかどうかを判定に使わない。
- **テナントがホスト名に現れない共有ホストは crate で判定できない**。`example.compute.amazonaws.com` のようにリストに載ったものは registrable domain が無い（＝そのホスト全体が公開サフィックス）ので、`psl::domain` が `None` のホストは「テナント識別子を足すか、新規の宛先として扱う」対象にする。載っていない共有ホストは通常のドメインと同じ形になるので、Adaptor 側の一覧で扱う。
- **判定できないときは許可しない**（[ADR 0015](0015-inspection-gate-fail-closed.md)）。解析できない URL、IP アドレス、`psl::domain` が `None` のホストから、既知の宛先と同じだと判断しない。
- **更新は依存の更新として行う**。リストの自動更新基盤は作らない（Issue #211 の対象外）。新しい版は `cargo update -p psl` で取り込み、そのときは上の表と同じ入力で判定が変わっていないことを確かめる。

## Consequences

- registrable domain を使う実装は、この crate のラッパーを 1 か所に置き、正規化と IP アドレスの拒否をその中で行う。各所で `psl` を直接呼ばない。
- テスト観点は[ランタイムのリスク別テスト計画](../testing/runtime-risk-test-plan.md)の RR-20 に置く。
- リストの更新は crate の公開に依存する。新しい共有ホストがリストに載るまでの間、そのホストは通常のドメインとして扱われる。この隙間は Adaptor 側の一覧と「登録されていない共有ホストでは自動実行しない」規則で埋める。
