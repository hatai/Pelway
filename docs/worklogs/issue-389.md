# Issue #389 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: task sandbox が外部 network にも接続され、gateway を通さず公開インターネットへ出られる。確かめ方: 外部 network に接続したコンテナを `check-sandbox` が拒否する fixture
- 失敗の筋: sandbox network が `internal` でなく作られる。確かめ方: `print-plan` の規則と、非 internal の既存 networkを `verify` が拒否する fixture
- 失敗の筋: egress gateway が内部 network か外部 network の片方にしか接続されず、許可された出口が成立しない 確かめ方: 同テストで、片方だけの network に接続したコンテナを `check-gateway` が拒否することを確かめる
- 失敗の筋: runtime の inspect 出力が期待と違うときに検査を通したことにし、規則が効いていない状態を見逃す 確かめ方: 同テストで、不正な JSON や network 情報を返す fake runtime に対して非 0 で失敗することを確かめる
- 失敗の筋: apply が途中で失敗したあと、片方の network だけが作られた状態を正常と扱う 確かめ方: 同テストで、作成済み network と欠けた network の組み合わせに対する `verify` の結果を確かめる
- 失敗の筋: IPv6 だけが制御から抜け、IPv4 では止まる公開あて先へ IPv6 で到達できる 確かめ方: 技術仕様の smoke 観点に公開 IPv4 / IPv6 両方の直接通信が遮断されることを書き、`scripts/tests/egress-host-docs.test.sh` で文言の存在を確かめる
- 失敗の筋: アプリ側の送信先制御（#182）と host 側の既定拒否の許可リストを二重管理し、両者のずれが許可漏れや過剰遮断を生む 確かめ方: 技術仕様で host 側は egress gateway という出口 role だけを管理し、最終あて先の許可は #182 が持つことを明記し、PR 本文の引用で目視確認する

## 失敗の筋（round 1 の最終）

- 失敗の筋: task sandbox が外部 network にも接続され、gateway を通さず公開インターネットへ出られる。確かめ方: 外部 network に接続したコンテナを `check-sandbox` が拒否する fixture
- 失敗の筋: sandbox network が `internal` でなく作られる。確かめ方: `print-plan` の規則と、非 internal の既存 networkを `verify` が拒否する fixture
- 失敗の筋: gateway が停止しており、許可された出口が成立しない。確かめ方: exited container を `check-gateway` が拒否する fixture
- 失敗の筋: Docker / Podman の inspect schema の差を誤読する。確かめ方: 両形式の fake inspect で正常系と異常系を確かめる
- 失敗の筋: Docker の host 隔離を実際より強く書く。確かめ方: `docs/technical.md` の記述と `egress-host-docs.test.sh`
- 失敗の筋: #182 と host 側で許可リストを二重管理する。確かめ方: host 側は出口 role だけ、最終あて先は #182 と書く
- 外した筋: apply が途中で失敗したあとの片方だけの network を独立した回帰テストで再現する筋。`verify` が network ごとに全件検査し、欠けた network を fail-closed にすることでカバーできると判断した

## 失敗の筋の見直し（round 2）

変化あり（理由: Claude の round 1 レビューで、DNS の経路、Docker の apply 経路、gateway の余分な接続、sandbox の capability が不足していると指摘されたため）。

## 失敗の筋（round 2 の最終）

round 1 の最終の 6 件を引き継ぎ、次を足す。
- 失敗の筋: sandbox network の runtime 内蔵 DNS が外部名を上流へ転送し、gateway を通らない DNS で情報が外へ出る。確かめ方: 技術仕様の smoke 観点と `egress-host-docs.test.sh`
- 失敗の筋: Docker に無い `network exists` を使い、冪等な apply が成立しない。確かめ方: Docker 形式の fake runtime で `apply` を 2 回実行する
- 失敗の筋: gateway が余分な network に接続され、意図しない境界へ橋渡しされる。確かめ方: `check-gateway` が余分な接続を拒否する fixture
- 失敗の筋: privileged / NET_ADMIN の sandbox が network 設定を変える。確かめ方: `check-sandbox` が privileged / CAP_NET_ADMIN を拒否する fixture

## 失敗の筋の見直し（round 3）

変化あり（理由: Claude の round 2 レビューで、非 internal の fixture が label の不一致で落ちる構造になり、internal 属性の検査を外しても試験が落ちないと指摘されたため）。

## 失敗の筋（round 3 の最終）

round 2 の最終を引き継ぎ、次を足す。
- 失敗の筋: fake runtime が label の scope を internal の値から作り、internal 属性の検査を外しても試験が落ちない。確かめ方: label が正しく internal だけが false の fixture を Docker / Podman で `internal が False です` の文言に固定する

## 失敗の筋の見直し（round 5）

変化あり（理由: Codex の round 4 レビューで、DNS の合格条件、check-* の名前検査、inspect の合成と複数応答、plan 規則の照合不足が指摘されたため）。round 4 は main 取り込みの衝突解消で、レビュー修正の round ではなかった。

## 失敗の筋（round 5 の最終）

round 3 の最終を引き継ぎ、DNS の合格条件を「上流で問い合わせを観測できないこと」に強め、次を足す。
- 失敗の筋: check-* が network 名の共通検査を通らず、同名指定で必要な network 集合が 1 件に潰れる。確かめ方: 同名指定を拒否する fixture
- 失敗の筋: 接続と稼働状態を別 inspect で読み、入れ替え中の 2 コンテナの結果を合成して合格する。確かめ方: container inspect が 1 回の fixture
- 失敗の筋: 複数オブジェクト・名無しの inspect 応答を最初の 1 件だけで通す。確かめ方: 負の fixture で拒否を確かめる
- 失敗の筋: plan 規則の照合が弱く、追加・重複の規則や Docker 側の規則を見逃す。確かめ方: 両 runtime で期待する 2 規則と厳密照合する

## 実装者メモ（round 1）

対象 head: d32b76f5163c0bd3ff1013f0437ba66250d5ebe1

1. 詰まった箇所: `scripts/egress-host-default-deny`: Docker inspect は `Internal` / `Labels`、Podman inspect は `internal` / `labels` を返し、片方の schema だけを読む最初の実装では Docker 形式の `verify` が失敗した。両形式を読むように直した。
2. 曖昧だった文: 「本 Issue の変更はマージまで行う → 紐づく PR が main にマージされていること」（Issue #389「受け入れ条件」）は、依頼文の「マージはしない。」と衝突する。Draft PR・レビュー・CI 緑まで行い、マージは指揮役と Kodiak に残すと解釈した。
3. 仮定と解釈: grilling Q1〜Q4 の承認どおり、内部 network と二重接続 egress gateway の topology を採用し、egress gateway は application integration gateway そのものではなく network 上の出口 role とした。Docker では外部 egress は同じ topology で止められるが、rootful bridge の host 到達は別制御が要ると限定した。
4. 足りなかった情報・検証手段: 濱田さんの OK が要るため、実際の `apply` と rootless Podman 実機プローブは実行できなかった。代わりに fake runtime による offline 検査だけを行い、pasta / slirp4netns 経路と公開 IPv4 / IPv6 / host / メタデータの smoke は観点の定義に留めた。
5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「実装者メモを書く」に「Issue がマージを完了条件にし、スレッド指示がマージを禁じるときは、Draft PR と緑の必須チェックまでを実装担当の終端と明記する」を足したい。

## 実装者メモ（round 2）

対象 head: 8f158bfafcb7d9a5e76910a74b0016eae03583ac

1. 詰まった箇所: 手順 6: verify は新規 advisory RUSTSEC-2026-0620 で `cargo deny` が失敗した。`curve25519-dalek` を 5.1.0 へ更新し、`cargo update` が tempfile の edge を getrandom 0.3.4 へ戻したため、範囲外の downgrade を避けて 0.4.3 のままにした。 2. 曖昧だった文: 「理由が書かれていない変更はレビューで must-fix、QA で不合格になる。」（`.agents/skills/implement-issue/SKILL.md`「Draft PR を作る」）は、方式の置き換えで消えた pin ごとに base の行と代替 pin を PR 本文へ書く必要があると解釈した。 3. 仮定と解釈: `--disable-dns` は例示であり、script は runtime の internal network が外部名を上流へ転送しないことを実機 smoke で確かめる運用に留める。gateway は内部・外部の 2 つだけ、sandbox は privileged / NET_ADMIN なしと解釈した。 4. 足りなかった情報・検証手段: Podman / Docker の internal network で runtime 内蔵 DNS が外部名を上流へ転送するかは、版依存で offline には確かめられない。実機 `apply` と rootless Podman 実機プローブは依然として人間の承認待ち。 5. 改善案: `.agents/skills/implement-issue/SKILL.md` の「実装者メモを書く」に、修正 round では「失敗の筋の見直し」「round の最終」「5 項目の memo」の 3 つをコミット前に点検する短い確認列表を足したい。

使ったスキル: implement-issue、grilling（ユーザーレベル）、stop-ai-slop-jp（ユーザーレベル）

## 実装者メモ（round 3）

対象 head: 579b559399e2b56f1240ede79d4361d9d74e3546

1. 詰まった箇所: round 3 の修正で pr-size が +809 / -63 となり、上限を 9 行超えた。worklog の失敗の筋を内容を保ったまま 1 項目 1 行に圧縮し、+796 / -63 に戻した。round 3 approve の印付き nit では、fake runtime の state コメントを scope 行と fallback に合わせ、Docker の修正版を系列ごとに書き直した。 2. 曖昧だった文: 「fake runtime は label の scope を internal の値から作っている」という指摘は、state ファイルに scope を独立に持たせる修正と、network 名からの fallback のどちらかに読めた。両方を入れ、既存 fixture の state 形式も壊れないようにした。 3. 仮定と解釈: DNS の nit は `--disable-dns` を script に足す (a) ではなく、runtime 版依存であることを仕様に書く (b) を選んだ。内部 network でコンテナ名解決まで止める挙動を、実機プローブなしに既定へ入れないため。 4. 足りなかった情報・検証手段: aardvark-dns の非転送が入った正確な版は offline では確かめられなかった。Docker の修正版はレビューが示した CVE-2024-29018 の情報を仕様に写した。 5. 改善案: `.agents/skills/implement-issue/SKILL.md` の pr-size の項に、worklog の round 追記で上限を超えたときは例外を求める前に、重複する説明を圧縮して上限内へ戻す選択肢を書きたい。

使ったスキル: implement-issue、receiving-code-review（ユーザーレベル）

## 実装者メモ（round 5）

対象 head: 8c7d55921b4e3b6a151ad16525c2c8e514aa6f6a

1. 詰まった箇所: 行数の上限いっぱいで、規則データのリテラルと説明文を意味の変わらない範囲で圧縮した 2. 詰まった箇所: #993（pin-project-lite の yanked）で verify が落ち、#999 のマージ後に取り込んで解消した 3. 詰まった箇所: マージコミットが素の git 名義で push に止められ、agent-gh 経由の amend で名義を直した

使ったスキル: implement-issue
