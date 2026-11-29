# Issue #389 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: task sandbox が内部 network だけでなく外部 network にも接続され、egress gateway を通さず公開インターネットへ出られる
  確かめ方: `scripts/tests/egress-host-default-deny.test.sh` で、外部 network に接続したコンテナを `check-sandbox` が拒否することを確かめる
- 失敗の筋: sandbox network が `internal` でなく作成され、見た目の名前だけでは外部遮断が効いていない
  確かめ方: 同テストで、`print-plan` の規則が sandbox network の `internal: true` を要求し、既存 network が非 internal のとき `verify` が失敗することを確かめる
- 失敗の筋: egress gateway が内部 network か外部 network の片方にしか接続されず、許可された出口が成立しない
  確かめ方: 同テストで、片方だけの network に接続したコンテナを `check-gateway` が拒否することを確かめる
- 失敗の筋: runtime の inspect 出力が期待と違うときに検査を通したことにし、規則が効いていない状態を見逃す
  確かめ方: 同テストで、不正な JSON や network 情報を返す fake runtime に対して非 0 で失敗することを確かめる
- 失敗の筋: apply が途中で失敗したあと、片方の network だけが作られた状態を正常と扱う
  確かめ方: 同テストで、作成済み network と欠けた network の組み合わせに対する `verify` の結果を確かめる
- 失敗の筋: IPv6 だけが制御から抜け、IPv4 では止まる公開あて先へ IPv6 で到達できる
  確かめ方: 技術仕様の smoke 観点に公開 IPv4 / IPv6 両方の直接通信が遮断されることを書き、`scripts/tests/egress-host-docs.test.sh` で文言の存在を確かめる
- 失敗の筋: アプリ側の送信先制御（#182）と host 側の既定拒否の許可リストを二重管理し、両者のずれが許可漏れや過剰遮断を生む
  確かめ方: 技術仕様で host 側は egress gateway という出口 role だけを管理し、最終あて先の許可は #182 が持つことを明記し、PR 本文の引用で目視確認する

## 失敗の筋（round 1 の最終）

- 失敗の筋: task sandbox が内部 network だけでなく外部 network にも接続され、egress gateway を通さず公開インターネットへ出られる
  確かめ方: `scripts/tests/egress-host-default-deny.test.sh` で、外部 network に接続したコンテナを `check-sandbox` が拒否することを確かめる
- 失敗の筋: sandbox network が `internal` でなく作成され、見た目の名前だけでは外部遮断が効いていない
  確かめ方: 同テストで、`print-plan` の規則が sandbox network の `internal: true` を要求し、既存 network が非 internal のとき `verify` が失敗することを確かめる
- 失敗の筋: egress gateway が必要な network に接続していても停止しており、許可された出口が成立しない
  確かめ方: 同テストで、network 接続がそろった exited container を `check-gateway` が拒否することを確かめる
- 失敗の筋: Docker と Podman の inspect schema の差を片方だけで読み、正しい network を不正と誤判定する、または不正を見逃す
  確かめ方: 同テストで Docker 形式と Podman 形式の fake inspect を使い、正しい network は通り、欠けた network・不正な JSON は失敗することを確かめる
- 失敗の筋: Docker Engine の internal network が host bridge 上のサービスまで遮断すると誤って書き、rootful Docker の host 隔離を実際より強く見せる
  確かめ方: `docs/technical.md` の runtime 差の記述を読み、`scripts/tests/egress-host-docs.test.sh` でその文言の存在を確かめる
- 失敗の筋: アプリ側の送信先制御（#182）と host 側の既定拒否の許可リストを二重管理し、両者のずれが許可漏れや過剰遮断を生む
  確かめ方: `docs/technical.md` で host 側は egress gateway という出口 role だけを管理し、最終あて先の許可は #182 が持つことを確認する
- 外した筋: apply が途中で失敗したあとの片方だけの network を独立した回帰テストで再現する筋。`verify` が network ごとに全件検査し、欠けた network を fail-closed にすることでカバーできると判断した

## 失敗の筋の見直し（round 2）

変化あり（理由: Claude の round 1 レビューで、DNS の経路、Docker の apply 経路、gateway の余分な接続、sandbox の capability が不足していると指摘されたため）。

## 失敗の筋（round 2 の最終）

round 1 の最終の 6 件を引き継ぎ、次を足す。
- 失敗の筋: sandbox network の runtime 内蔵 DNS が外部名を上流へ転送し、egress gateway を通らない DNS の経路で情報が外へ出る
  確かめ方: 技術仕様の smoke 観点に外部名の名前解決が成功しないことを書き、`scripts/tests/egress-host-docs.test.sh` で文言の存在を確かめる
- 失敗の筋: Docker に無い `network exists` を使い、Docker では既存 network の判定と冪等な apply が成立しない
  確かめ方: `scripts/tests/egress-host-default-deny.test.sh` で Docker 形式の fake runtime に `apply` を 2 回実行し、`network inspect` を使い `network exists` と再作成が無いことを確かめる
- 失敗の筋: egress gateway が必要な 2 つの network に加えて別 network にも接続され、意図しない境界へ橋渡しされる
  確かめ方: 同テストで余分な network に接続した gateway を `check-gateway` が拒否することを確かめる
- 失敗の筋: privileged または NET_ADMIN の sandbox が network 設定を変え、内部 network だけへの接続という前提を崩す
  確かめ方: 同テストで privileged / CAP_NET_ADMIN の fixture を `check-sandbox` が拒否することを確かめる

## 失敗の筋の見直し（round 3）

変化あり（理由: Claude の round 2 レビューで、非 internal の fixture が label の不一致で落ちる構造になり、internal 属性の検査を外しても試験が落ちないと指摘されたため）。

## 失敗の筋（round 3 の最終）

round 2 の最終を引き継ぎ、次を足す。
- 失敗の筋: fake runtime が label の scope を internal の値から作り、非 internal の fixture が label の不一致で落ちるため、internal 属性の検査を外しても試験が落ちない
  確かめ方: fake runtime が scope を label・network 名から独立に保持し、label が正しく internal だけが false の fixture を Docker / Podman の両形式で `internal が False です` の文言で確かめる

## 実装者メモ（round 1）

対象 head: d32b76f5163c0bd3ff1013f0437ba66250d5ebe1

1. 詰まった箇所: `scripts/egress-host-default-deny`: Docker inspect は `Internal` / `Labels`、Podman inspect は `internal` / `labels` を返し、片方の schema だけを読む最初の実装では Docker 形式の `verify` が失敗した。両形式を読むように直した。
2. 曖昧だった文: 「本 Issue の変更はマージまで行う → 紐づく PR が main にマージされていること」（Issue #389「受け入れ条件」）は、依頼文の「マージはしない。」と衝突する。Draft PR・レビュー・CI 緑まで行い、マージは指揮役と Kodiak に残すと解釈した。
3. 仮定と解釈: grilling Q1〜Q4 の承認どおり、内部 network と二重接続 egress gateway の topology を採用し、egress gateway は application integration gateway そのものではなく network 上の出口 role とした。Docker では外部 egress は同じ topology で止められるが、rootful bridge の host 到達は別制御が要ると限定した。
4. 足りなかった情報・検証手段: 濱田さんの OK が要るため、実際の `apply` と rootless Podman 実機プローブは実行できなかった。代わりに fake runtime による offline 検査だけを行い、pasta / slirp4netns 経路と公開 IPv4 / IPv6 / host / メタデータの smoke は観点の定義に留めた。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「実装者メモを書く」に「Issue がマージを完了条件にし、スレッド指示がマージを禁じるときは、Draft PR と緑の必須チェックまでを実装担当の終端と明記する」を足したい。

## 実装者メモ（round 2）

対象 head: 8f158bfafcb7d9a5e76910a74b0016eae03583ac

1. 詰まった箇所: 手順 6: verify は新規 advisory RUSTSEC-2026-0620 で `cargo deny` が失敗した。`curve25519-dalek` を 5.1.0 へ更新し、`cargo update` が tempfile の edge を getrandom 0.3.4 へ戻したため、範囲外の downgrade を避けて 0.4.3 のままにした。
2. 曖昧だった文: 「理由が書かれていない変更はレビューで must-fix、QA で不合格になる。」（`.agents/skills/implement-issue/SKILL.md`「Draft PR を作る」）は、方式の置き換えで消えた pin ごとに base の行と代替 pin を PR 本文へ書く必要があると解釈した。
3. 仮定と解釈: `--disable-dns` は例示であり、script は runtime の internal network が外部名を上流へ転送しないことを実機 smoke で確かめる運用に留める。gateway は内部・外部の 2 つだけ、sandbox は privileged / NET_ADMIN なしと解釈した。
4. 足りなかった情報・検証手段: Podman / Docker の internal network で runtime 内蔵 DNS が外部名を上流へ転送するかは、版依存で offline には確かめられない。実機 `apply` と rootless Podman 実機プローブは依然として人間の承認待ち。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「実装者メモを書く」に、修正 round では「失敗の筋の見直し」「round の最終」「5 項目の memo」の 3 つをコミット前に点検する短い確認列表を足したい。

使ったスキル: implement-issue、grilling（ユーザーレベル）、stop-ai-slop-jp（ユーザーレベル）
