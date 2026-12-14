# 調査報告: Brezel をポリシー層の先行事例として監査し、借りる概念を整理する（#1138）

## 0. 監査した版（固定）

| 対象 | ブランチ | commit SHA | commit 日時 (UTC) | 取得日時 (JST) |
|---|---|---|---|---|
| infercrane/brezel | main | `3159864d79159564da4be31db223aa09804fa465` | 2026-10-07T01:14:38Z | 2026-12-11 11:30 |
| infercrane/infercrane | main | `f0c263469744c67a15f5d939870d3ddd0c2db420` | 2026-12-08T12:23:35Z | 2026-12-11 11:58 |
| docs.infercrane.com/integrations/brezel-sandboxes | 版指定なし | - | - | 2026-12-11 11:58 より前 |

- 取り方は `gh api repos/<owner>/<repo>/tarball/<sha>`。tarball の SHA-256 は brezel が `53f5698f65f1b88b3b365e3c3c561acb6baff8679b4a587421ede60f5f55c477`、infercrane が `3f9402e0dea5e7b9b01baf77a343f5d770b7d5503b9b34043eed1611f59ce673`。
- brezel の main には 10-07 以降の commit が無い。ほかのブランチ（dependabot 10 本、`goal/dashboard-readiness-brezel`、`perf/dax-memory-reserve`）は読んでいない。
- infercrane/infercrane は Issue 本文の監査対象ではないが、借りる候補のうち 4 つ（1 の承認済み環境の対応表、6 の usage ledger、8 の所有権の解決、9 の preview の再仲介）の実装が brezel のリポジトリに無く、こちらの統合層にあった。質問への回答で読み対象に加えた（§6）。
- Pelway 側の正本は `origin/main` `23e1bae401547a085780af3fe0dba02f9f925738` で読んだ。

**読み方**。「確認」は上記の版のコードを読んで確かめたこと。「主張」は文書に書かれているがコードでは確かめていないこと。「未確認」は確かめられなかったこと。外部コードは読んだだけで、ビルド・実行・導入・セルフホストはしていない。ファイル名と行番号は上記の版のもの。`B/` は brezel、`I/` は infercrane/infercrane のルート。

## 1. まとめ

借りる・借りないは調査担当の推奨で、最終決定は hatai。

| # | 概念 | 推奨 | 行き先 |
|---|---|---|---|
| 1 | 承認済みの環境だけを使い、任意イメージや env を許さない | 借りる | #184 |
| 2 | egress 既定拒否 | 方式は借りない。提供元の能力を確かめて作れないときは止める入口だけ借りる | #184 |
| 3 | TTL と自動 standby の 2 つの時計 | 借りる | #210 と #184 |
| 4 | 引数配列と、結果不定の再試行をしないこと | 規則は既にあるので借りない。実装の型を 3 つ参照 | 新規 Issue 不要。#184 の実装時 |
| 5 | 資格確認の境界を明記する文書の型 | 借りる | #184 と文書の書式（新規 Issue の要否は §8） |
| 6 | 内容を記録しない usage ledger | 借りる | #210 |
| 7 | 短命の connector session | 一部借りる | #190 |
| 8 | 所有権を先に解決し、提供元の ID を渡さない | 借りる | #184 |
| 9 | bounded commands と preview の再仲介 | bounded commands は借りる。preview の再仲介は借りない | #184。preview は行き先なし |

前提は変わらない。Brezel を依存先として採用しない（§2）。boat.dev は対象外（§2）。本レポートは設計材料で、実装はしない。

## 2. 前提の確認

- **依存不採用（成熟度）**。`B/docs/STATUS.md` は「Self-hosted private-tenant developer preview」を現在のラベルとし、「It must not be described as a cluster, highly available, hostile shared-multitenant, or public-production system」と書く。`B/docs/STATUS.md` の Not implemented に「hostile shared-multitenant isolation assurance」「OIDC, organizations, RBAC, approvals」がある。この前提はコードを読んで変わらない。Brezel 本体は E2B Runtime（`B/deploy/single-host/engine.lock` の upstream commit `767ceb4b`）にローカルパッチ 24 枚を当てたものを隔離基盤として使い、その上に API と lifecycle を被せている（`B/README.md`「How it works」、`B/docs/decisions/0002-runtime-substrate.md`）。
- **boat.dev 対象外（ADR-0008）**。本調査で boat.dev は読んでいない。Issue 本文の前提（EU リージョンのみで国内限定方針と衝突）をそのまま保つ。
- **製品側と開発側の sandbox**。本レポートの「実行環境」はすべて製品側（AI Bot のタスクの実行環境）を指す。`docs/research/microsandbox.md`（#836）、`docs/research/docker-sandboxes.md`（PR #693）、#570 は実装担当の sandbox の記録で、本レポートの対象では無い。両者で共通する正本は引用した場合だけ挙げる。

## 3. 9概念

### 3.1 immutable な環境リビジョン（承認済みだけを使い、任意イメージや作成時の env を許さない）

**(1) Brezel の実装**

- 環境は内容アドレスの revision になる。`B/internal/domain/types.go:66-75`（`Environment`）、`B/internal/service/service.go:239-309`（`CreateEnvironment`）、`service.go:2217-2223`（`revisionID`。sha256 の先頭 24 hex）。
- 検証は形式だけ。`B/internal/domain/validation.go:21-38`（`ValidateEnvironment`）は backend が `microvm` であること、template 名が空でないこと、`image_digest` が空か `sha256:` で始まることを見る。署名の検証、allowlist、資格確認のレシートとの突き合わせは無い。
- sandbox の作成要求に env の欄は無い。`service.go:230-237`（`CreateSandboxInput`）と `B/spec/v1alpha1/sandbox.schema.json`（`additionalProperties: false`）。未知の欄は拒否する（`B/internal/httpapi/server.go:1141-1154` の `DisallowUnknownFields`）。
- 作成時の確認は「その revision が project に存在するか」だけ。`B/internal/service/sandbox_admission.go:62-64`。承認の gate は無い。CLI と SDK は呼び出し側が任意の template 名を指定できる（`B/sdk/python/src/brezel/client.py:163-178` の `_ensure_environment`）。
- コマンド単位の env は受け取る。`B/internal/service/guest.go:32-37`（`RunCommandInput.Env`）、`guest.go:360-372`（128 エントリ、65536 バイトまで）。
- 「承認済みだけを使う」は InferCrane の統合層が持つ。`I/internal/brezelsandbox/client.go:38-47`（`Config.Templates`）は安定 ID と environment revision の対応表で、`New`（`116-157`）は表が空なら起動しない。`Create`（`312-357`）は表に無い ID を「template is not approved」で拒否し、`"allow_internet": false` を固定する。
- 統合層の顧客 API は network mode が `offline` のみ（`I/internal/controlapi/native_sandboxes.go:271-274`）。コマンドの env はプレースホルダー `INFERCRANE_API_KEY=brezel://infercrane/model-session` の 1 組だけ（`780-785`）。
- 環境そのものの資格確認は無い。後述の資格確認（§3.5）は稼働中の Brezel 本体の revision と host 単位で、環境 revision 単位では無い。「承認済み」は運用者が対応表に書いたこと、で止まっている。

**(2) Pelway との重なり**: 重なる。

- `docs/technical/v0.7/body/03-ai-bot-runtime.md:109`「起動controllerは許可済みイメージとvolumeだけを受け付ける」
- `docs/adr/0013-acp-agent-kind-declarations.md:17`（起動コマンドは argv 配列）、`:24-31`（環境変数の継承規則。許可リストだけ、既定は空、Pelway の秘密は載せられない）
- `docs/technical/v0.7/body/10-domestic-only.md:50`（image は固定 hash と license を付けて搬入）
- #184（提供元インターフェース）。承認済みイメージを誰がどこに保持するかまでは書いていない。

**(3) 推奨**: 借りる。

- 借りるのは、安定 ID と承認済み revision の対応表を運用者だけが持ち、呼び出し側は安定 ID しか指定できない形。未知の欄を拒否すること。env は許可リストかプレースホルダーだけ通すこと。
- 理由: Pelway は「許可済みイメージだけ」を方針として持つが、承認をどこに保持するかが未定義。統合層の対応表は小さく、#184 の提供元インターフェースにそのまま載る。Brezel 本体の内容アドレス revision だけでは「承認済みだけを使う」を強制できない。この差は Pelway でも同じく出る。
- 行き先: #184。提供元インターフェースの要件に「環境は承認済みの対応表経由で指定する」「作成要求は閉じた型」を足す。

### 3.2 egress 既定拒否

**(1) Brezel の実装**

- API の既定は拒否。`B/internal/domain/types.go:85-89` の `AllowInternet` は bool の零値が `false`。`B/spec/v1alpha1/sandbox.schema.json` は `allow_internet` を required、default `false` にする。`validation.go:73-80`（`ValidateNetwork`）は空欄と改行だけを見る。
- 提供元が既定拒否を強制できないときは sandbox を作らない。`B/internal/backend/backend.go:169-175`（`Preflight`）。
- 要求の組立て。`B/internal/backend/e2b/client.go:172-214`（`Create`）は `allow_internet_access`、`allowPublicTraffic: false`、`allowOut`、`denyOut` を engine に渡す。`denyOut` には、許可先のリスト（`allowOut`）が空でなく、`allow_internet` が false で、外向き通信の全範囲を表す `0.0.0.0/0` がまだ無いときだけ、`0.0.0.0/0` を足す（`client.go:38`、`188-199`）。
- パケットを落とすのは engine 側で、未確認。egress や network のパッチは `B/third_party/e2b-runtime/patches/` の 24 枚に無い（rootfs、NBD、snapshot、CPU、envd process など）。
- host 側の firewall はゲストの egress を許す。`B/deploy/single-host/install.sh:519-540` は UFW が有効で `10.11.0.0/24`（Firecracker のゲスト network）の許可が 2 本以上あることを要求し、無ければ `ufw route allow out on <egress-interface> from 10.11.0.0/24` を案内する。遮断は sandbox ごとの engine 側の規則に任せている。
- 要求の組立てを確認したことと、通信が遮断されたことを確認したことは分ける。前者は単体試験が確認している（`B/internal/backend/e2b/client_test.go:91-109`、`145-190`）。後者は、確認した経路では、既定拒否のときにパケットが遮断されることを検証する手順を見つけられなかった。確認した経路は、conformance の 29 手（`B/internal/conformance/run.go:155-509`）、ゲスト内でコマンドを実行する箇所（`run.go:314`、`322`、`328`、`B/internal/perfbench/client.go:257`、`B/internal/perfbench/runner.go:291`、`402`、`817-821`、`B/deploy/qualification/dual-independent-hosts.sh:272`、`353`、`374`）、`B/deploy/` 以下の script、`.github/workflows/` の 4 本。`deploy/` 以下で見つかった外へ出る操作と `curl`・`wget` の用途は、次の 2 つに書く。実際に通信が遮断されることは未確認で、外部コードを実行して確かめてもいない。
- `deploy/` 以下には、sandbox の中から外へ出る操作がある。browser の資格確認（`B/deploy/browser/README.md:55-64`、`B/deploy/browser/qualify.mjs:19-33`）は、CDP（Chrome DevTools Protocol。Chromium を遠隔から操作するための protocol）で接続したゲスト内の Chromium で `https://example.com/` を開き、title が `Example Domain` であることを確かめる（`qualify.mjs:26-33`）。この手順は、外への通信が許可されていることを確かめるものである。既定拒否のときに通信が遮断されることを確かめる手順では無い。README はこの手順を named-host の release 資格確認として手作業で行うものとして案内している。`deploy/` 以下の script と `.github/workflows/` の 4 本に、この手順を呼び出す箇所は無い。
- `deploy/` 以下の `curl` と `wget` の用途は 3 つある。いずれも sandbox の中から外の network へ出るものでは無い。(a) host や `brezeld` のコンテナから、API の readiness を `/readyz` で見る（`B/deploy/qualification/dual-independent-hosts.sh:98`、`159`、`B/deploy/public-edge/preflight.sh:54`、`B/deploy/single-host/benchmark.sh:163`、`B/deploy/single-host/qualify.sh:165`、`B/deploy/single-host/host-reboot-drill.sh:210`、`B/deploy/single-host/compose.yaml:116`）。(b) host から API を呼び、他方の host の sandbox と workspace に対する操作（GET・DELETE・POST。command の実行の要求を含む）が 404 で拒まれることを確かめる検査（`dual-independent-hosts.sh:289-341`。呼び出しは `886-887`）。(c) ゲスト内で、Chromium の debugging 用の endpoint（loopback 宛ての `/json/version`）の応答を待つ（`B/deploy/browser/launch-browser.sh:200`）。
- `allow_internet: true` は明示の逃げ道で、connector の制御を迂回する（`B/docs/API.md`「Sandboxes」）。統合層は顧客がこれを選べなくしている（§3.1）。

**(2) Pelway との重なり**: 重なる。

- `docs/technical.md:82-121`「実行環境のegress制限のホスト側担保（提案）」。#205（CLOSED）、#389（CLOSED）。
- `docs/technical/v0.7/body/10-domestic-only.md:35-45`（`core_domestic_policy` と `integration_grant`）、`docs/technical/v0.7/body/08-decisions-open.md:46`（A8）。
- アプリ側の送信先制御は #182（OPEN）。
- 実装は `scripts/egress-host-default-deny` と `scripts/tests/egress-host-default-deny.test.sh`。測定は `docs/research/sandbox-isolation-measurements.md` §4。

**(3) 推奨**: 方式は借りない。入口を 1 つ借りる。

- 借りない理由: Pelway は #389 で「sandbox は内部 network だけに接続し、egress gateway だけが外へ出る」を host 側の構成で決めていて、pasta や slirp4netns でも効くようにしている。Brezel は host 側でゲストの egress を許し、sandbox ごとの engine の規則に頼る。Pelway の方式のほうが host 側の不変条件が多い。加えて、確認した経路には Brezel が egress の遮断を検証する手順が見つからなかった（§3.2）。遮断されていないことを確かめたわけではない。
- 借りるのは `Preflight` の形。提供元が「既定拒否を強制できる」ことを宣言しており、宣言が無ければ外へ出せない sandbox を作らない（`B/internal/backend/backend.go:173-175`）。統合層も同じく能力が揃わなければ 503 を返す（`I/internal/controlapi/native_sandboxes.go:183-201` の `managedSandboxCapabilitiesReady`）。
- 行き先: #184。提供元インターフェースの能力条件に「既定拒否を強制できること、確かめられない場合は sandbox を作らないこと」を足す。

### 3.3 TTL と自動 standby（ゲストの活動では絶対期限を延ばせない）

**(1) Brezel の実装**

- `B/internal/domain/types.go:77-83`（`Lifecycle`）。`validation.go:40-71` は `expires_after_seconds` を 30 秒から 30 日、`standby_after + grace < expires` に制限する。
- 絶対期限は作成時に決まる。`service.go:443`。sandbox の `ExpiresAt` への代入は、試験を除くコードにこの 1 箇所だけ（`grep -rn "ExpiresAt"` で確認）。
- 活動の記録が動かすのは `LastActiveAt` と `StandbyEligibleAt` だけ。`service.go:1643-1692`（`standbyEligibleAt`、`markSandboxActive`、`recordActivityLocked`）。ゲスト操作の開始と終了で呼ばれる（`guest.go:270-277`、`290-298`）。
- 再開は残り時間を渡すだけで期限を伸ばさない。`service.go:758-771`（`Resume`）。期限を延ばす API は無い（`B/internal/httpapi/server.go:166-211` の route 一覧）。ただし filesystem checkpoint から新しい sandbox を作れば新しい TTL になる。
- 自動 standby は製品の service だけで行う。`service.go:1438-1520`（`reconcileAutoStandby`、`pauseIfIdle`）。engine 側の auto pause は `false`（`B/internal/backend/e2b/client.go:174-178`）。
- 試験: `B/internal/httpapi/server_test.go:819-820`（自動 standby が expiration を変えないこと）、`:881`（ゲスト操作のあと `ExpiresAt` が変わらないこと）。

**(2) Pelway との重なり**: 一部重なる。

- `docs/technical/v0.7/body/13-operational-defaults.md:36`（R04。1 run は最長 60 分）、`:39`（R07。task の内部作業は無活動 30 日で停止要求、checkpoint の期限）、`:33-34`（R01 と R02。保持期限を編集や閲覧で延長しない）
- `docs/technical/v0.7/body/08-decisions-open.md:44`（A6。使い捨て container と永続 checkpoint の分離）
- Pelway は task 単位で、sandbox に「稼働」と「待機」の状態を持たない。実行環境の期限について同じ形の規則が置ける正本は #210（稼働時間の計量）。

**(3) 推奨**: 借りる。

- 借りるのは、idle の期限と絶対期限を別の時計にし、活動が延ばせるのは idle の期限だけという不変条件。
- 理由: Pelway は R04 と R07 で上限を決め、保持期限については R01 と R02 で「閲覧で延長しない」という同じ形を採っている。実行環境の稼働期限について、活動が延ばせるのが idle の期限だけであることを固定した記述は無い。
- 行き先: #210 で計量の単位を決めるときに「稼働」と「待機」の区切りを同じ場所で決める。standby をいつ使うかは #184。使い捨て container のままでは standby が要らないので、入れるかは hatai の判断。

### 3.4 引数配列と、結果不定の再試行をしないこと

**(1) Brezel の実装**

- コマンドは argv の配列で受け、シェル文字列は受けない。ただし「引数配列のみ」ではなく、`cwd` と `env` も受け取る。`B/internal/service/guest.go:32-37`。`guest.go:341-377`（`validateRunCommand`）は argv を 1 から 256 個、合計 32768 バイト、空文字と NUL と非 UTF-8 を拒否する。
- stdin を開かず、PTY の data が来たら error にする。`B/internal/backend/e2b/guest.go:87-92`、`153-154`。
- 開始は 1 回だけ。stream が切れたら同じ process に再接続し、journal の続きを受け取る。開始を送り直さない（`guest.go:194-199` の注釈、`245-310` の `recoverGuestProcess`。再接続は 3 回まで）。journal が無ければ終了状態だけ待ち、出力は不完全として返す。
- 利用者から見ると、終端の event が無いまま終わった stream は結果不明。`B/internal/httpapi/server.go:652-702` は `error` event を足して終える。成功の exit code 0 も必ず `exit_code` を付ける（`server.go:704-734`）。
- SDK は再試行しない。`B/sdk/python/src/brezel/client.py:255-324`。argv は文字列の空でない並びだけを受け付け、単体の文字列、バイト列、文字列以外の要素を含む入力は `ValueError` で拒否する（`client.py:265-266`）。exit code が無ければ `command_indeterminate`。redirect も追わない。
- 冪等性の対象を分けている。lifecycle の変更は `Idempotency-Key` を必須にし、コマンド実行とファイル書き込みと preview の lease は対象外（`B/docs/API.md:11-12`、`B/docs/THREAT_MODEL.md:344-347`）。
- 統合層はさらに狭くする。`I/internal/controlapi/native_sandboxes.go:756-785`（argv は 128 個まで、cwd は `/workspace` の下だけ、env はプレースホルダーだけ）。結果は `command.completed`、`command.unconfirmed`、`command.cancelled` に分けて記録する（`816-835`）。

**(2) Pelway との重なり**: 重なる。規則は既にある。

- 引数配列: `docs/adr/0013-acp-agent-kind-declarations.md:17`、`docs/technical/v0.7/body/11-integrations.md:47`
- 再試行しない: `docs/adr/0008-llm-provider-and-byok.md:29`（結果が不明な要求を自動で送り直さない）、`docs/technical/v0.7/body/10-domestic-only.md:63`（D3）、`docs/technical/v0.7/body/03-ai-bot-runtime.md:166`（確定未実行の証拠も冪等の保証も無ければ再試行は保留）、`:79-80`（手順 7 と 8。開始記録後の crash と応答断は `outcome_unknown` とし、同じ開始記録から再実行しない）
- `docs/technical.md:288-294`（二重実行への対策）、`docs/technical.md:188-189`（HTTP client と proxy の自動再試行を禁止、timeout は結果不明）
- `docs/adr/0015-inspection-gate-fail-closed.md:13`（送出後の結果不明は `outcome_unknown` の規則に従う）
- 開発エージェント側の同じ規律は `docs/agents/principles.md:21`（`unknown-result-no-retry`）、`docs/agents/conductor-context.md:70-74`、`docs/agents/invariants.md:30`。こちらは製品側の実行環境とは別の正本。

**Pelway の原則との関係**: 矛盾しない。Pelway の原則は外部への副作用（dispatch）を主対象に書かれている。Brezel は同じ原則を sandbox 内のコマンド実行にまで適用し、API の型で「冪等にできる操作」と「replay-safe でない操作」を分けた例になる。Pelway は `docs/technical.md:188-189` でツール実行に同じことを言っているので、追加の規則は要らない。

**(3) 推奨**: 規則は借りない。実装の型を 3 つ参照する。

- 参照する型: (a) 冪等にできる操作だけ `Idempotency-Key` を要求し、そうでない操作は要求しない（再送を誘わない）。(b) 終端の event を必ず付け、exit code 0 を省略しない。(c) stream の再接続は開始を送り直さず journal から読む。
- 行き先: 新規 Issue は不要。(a) と (b) は #184 でコマンド実行の界面を作るときの観点。(c) は Pelway が microVM の guest agent を持つときの候補で、今は記録だけ。

### 3.5 資格確認の境界を明記する文化と文書の型

**(1) Brezel の実装**

文書:

- `B/docs/STATUS.md`: 現在のラベル、Implemented の表の「Current boundary」、Not implemented、資格確認した revision の完全な SHA。
- `B/docs/THREAT_MODEL.md`: 「Deployment profiles」（使い方ごとの isolation の主張）、15 の「Core invariants」、「Developer-preview connector limits」、「Out of scope for the first release」、「Required validation」（未実施を含む検証の一覧）。
- `B/docs/ENGINEERING-STRATEGY.md:472-531`: 証拠の段階 L0 から L5（どこで確認したかで、出してよい主張を縛る）、Publication rules。
- `B/docs/ARTIFACT-SUPPLY-CHAIN.md`: 「an install provenance record, not a signature, hardware attestation, or reproducible-build claim」と、air-gapped を名乗る前に残る作業。
- `B/docs/decisions/0003-connector-lease-preview.md`: 盗まれた lease は sandbox が `running` の間は更新できる、したがって assurance の label を持たない、と限界を書く。
- InferCrane 側: `I/docs/testing/scaleway-brezel-real-evidence.md`。「Qualification boundary」（確認した対象の表）、「Directly observed public boundary」（観測日と観測した事実）、「Claims intentionally not made」。

コード:

- `/v1/capabilities` が常に `qualification` と `qualification_note` を返す。`B/internal/httpapi/server.go:493-505`。既定は `unverified`（`server.go:138-140`）。reporter は必須（`server.go:154-156`）。
- 資格確認のレシートは稼働中の完全な Git revision と一致し、5 種の報告の SHA-256 がすべて揃うときだけ有効。`B/internal/qualification/receipt.go:60-119`。
- receipt に保証の程度を書く。`service.go:1072` の `Assurance: "signed control-plane claim; not hardware attestation"`。
- 統合層はこれを gate に使う。`I/internal/controlapi/native_sandboxes.go:183-201`。usage の応答には `billing_status: not_an_invoice` と `content_recorded: false` を付ける（`704-720`）。

限界: `THREAT_MODEL.md` は目標と実装が混在している（§5 の 3）。

**(2) Pelway との重なり**: 重なる。

- `docs/technical/v0.7/body/10-domestic-only.md:74`（観測 1 回で永続の保証にしない。対象版、固定設定、OS、driver、ネットワーク、観測点、未観測部分を結果に添える）、`:67`（D7。未確認経路を残して適合とはしない）
- `docs/research/oss-agent-execution-and-safety.md:7-13`（調査日、判定 3 種、「未確認」の定義、何も実行していないこと）
- `docs/adr/0007-signed-audit-checkpoints.md:15`（検出の意味と限界）

**(3) 推奨**: 借りる。

- 借りるのは 3 つ。(a) 稼働中の版に結んだ資格確認の状態を API が常に返し、無ければ `unverified` と示すこと。(b) 証拠文書の並び（確認した対象、直接観測したこと、意図的に主張しないこと）。(c) 証拠の段階の表。
- 理由: (a) は、運用者が事前に確かめた版と、いま動いている提供元の能力とを結び付けて見えるようにするために借りる。資格確認の状態が提供元の応答に常に載り、確認が無ければ `unverified` と示されれば、確認していないものを確認済みと誤認する余地が減る。Brezel は状態を稼働中の revision に結び、既定を `unverified` にしている（上の (1)）。これを #184 の提供元インターフェースに載せると、§3.2 (3) の能力条件と同じ場所で、版が変わったときに状態が `unverified` に戻るかどうかを提供元ごとに比べて監査できる。(c) は、観測の限界を残すという既存の検証方針に沿うために借りる。証拠の段階の表は、どこで確認したかによって出してよい主張を縛る。これは、観測 1 回で永続の保証にしないことと、未確認経路を残して適合とはしないこと（上の (2)）を、主張の書き方に落とす形になる。(b) の証拠文書の並びも、確認した対象、観測したこと、主張しないことを並べて限界を文書に残す点で同じ理由である。
- 借りないのは、証拠文書に host の IP アドレスや公開 endpoint の名前を書く形。InferCrane の証拠文書はこれらを含む。これは調査担当の推奨で、Pelway に本番 host の IP アドレスや公開 endpoint 名を文書に載せない規則は見つかっていない。近い観点は skill security-review の「秘密と個人の情報の露出」（開発機のホスト名が `docs/worklogs/` やコメントに出ていないこと）だけである。
- 行き先: (a) は #184（提供元の能力開示に資格確認の状態を含める）。(b) と (c) は `docs/research/` の調査文書と検証記録の書式。既存の「この文書の前提と読み方」の節に足す小さな変更で、新規 Issue にするかは hatai の判断（§8）。

### 3.6 内容を記録しない usage ledger

**(1) Brezel の実装**

- Brezel 本体に usage ledger の集計は無い。あるのは内容を含まない lifecycle event と metrics。`B/internal/domain/types.go:136-146` の `Details` は自由な map で、型では強制されていない。
- 記録している details は、`command.started`（`execution_id`、`timeout_seconds`）、`command.finished`（`execution_id`、`duration_ms`、`output_bytes`、`exit_code`、`result`）、`file.written` と `file.read`（`bytes`）。`B/internal/service/guest.go:79`、`99-113`、`157`、`193`。argv、stdout、path、ファイル名は記録しない。
- metrics の label は閉じた enum。`B/internal/telemetry/metrics.go:1-5`。`B/internal/telemetry/command_diagnostics.go` の `CommandDiagnostic` は拡張できる label を持たず、`ObserveEvent` は payload を受け取らない。
- access log は request ID、method、route の pattern、status、所要時間だけ。`B/internal/httpapi/server.go:1045-1051`。
- 試験: `B/internal/httpapi/server_test.go:1984-2055`（argv、ファイルの内容、path が永続状態に含まれないことを `bytes.Contains` で確かめる）、`:2397`、`:2435`。
- usage ledger の実体は統合層。表 `sandbox_usage_events`（`I/internal/store/migrations/068_native_sandboxes.sql`）には、ID と種類の文字列の列（`event_id`、`tenant_id`、`sandbox_id`、`provider_operation_id`、`event_type`、`template_id`、`runtime_class`、`command_exit_class`）と、数値の列（稼働と待機のミリ秒、command の所要時間、ファイルの出入りの byte 数、preview の要求数）がある。書き込み側（`I/internal/store/native_sandboxes.go:249-259`）はこれらの列を保存する。コマンド本文、stdout、ファイル名や path を入れる専用の列は無い。文字列の列に入る値は書き込み側で組み立てたものに限られ、`provider_operation_id` には provider の操作 ID、要求ごとの hash、状態観測の識別子、冪等 key から派生した文字列が入り、`command_exit_class` には command の終了時に `success`、`nonzero`、`unknown`、`cancelled` のどれかが入り、それ以外の event では空になる。表の側にこれらの文字列の値を縛る CHECK 制約は無い（数値の列には 0 以上の CHECK がある）。
- 稼働時間は状態が変わったときに 1 回だけ計上する。`I/internal/store/native_sandboxes.go:193-247`（`RecordNativeSandboxTransition`）。`FOR UPDATE` で行を取り、経過時間を前の状態に応じて稼働か待機に足し、event ID を sha256 で作って `ON CONFLICT DO NOTHING` で入れる。
- 顧客の操作は計上の起点を動かさない。`I/internal/store/migrations/074_managed_sandbox_spend.sql` の注釈。
- event の追加は冪等で、tenant に属する sandbox だけ（`I/internal/store/native_sandboxes.go:249-270`）。集計は tenant ごと（`272-276`）。event の details は allowlist だけ通す（`I/internal/brezelsandbox/client.go:779-797`）。

**(2) Pelway との重なり**: 重なる。

- `docs/adr/0007-signed-audit-checkpoints.md:27-30`（記録しない: メッセージ本文、ツール引数、秘密）
- `docs/technical/v0.7/body/04-data-api-realtime.md:27`（`audit_events`。秘密と prompt 全文を既定で含めない）
- `docs/technical/v0.7/body/13-operational-defaults.md:41-43`（R09 から R11）、`:48`（R16）
- #210（実行環境の稼働時間を原価として計量する。OPEN）。計量の単位が未決。

**(3) 推奨**: 借りる。

- 借りるのは 2 つ。(a) 計量の値を数値の列に入れ、内容を渡す専用の列を持たない表にすること（Brezel 本体の自由な map ではなく統合層の表の形）。先行事例の表にも ID と種類の文字列の列はある。Pelway 側で表を数値の列だけにするのは、先行事例の形をさらに狭めた Pelway 側の追加提案である。(b) 状態が変わったときに冪等に区間を計上し、顧客の操作で起点を動かさないこと。
- 理由: Pelway は監査で「記録しない項目」を決めているが、稼働時間の計量にはまだ当てられていない。#210 が単位を決めるときに、表の形ごと決めれば後から内容を足しにくい。
- 行き先: #210。

### 3.7 短命の connector session だけを注入する

**(1) Brezel の実装**

- connector はあて先、許可する method と path、opaque な `secret://` の handle を持つ。`B/internal/domain/types.go:159-170`、`validation.go:111-144`。
- broker が無ければ connector 付きの sandbox を作らない。`B/internal/backend/backend.go:191-193`。
- lease は Ed25519 の署名付きで、project、sandbox、connector の revision、発行時刻、期限、nonce に結ぶ。`B/internal/connector/broker.go:98-118`（`Issue`）。寿命は 30 秒から 15 分（`70-93` の `NewBroker`）で、既定は 5 分（`B/cmd/brezeld/main.go:181`）。
- ゲストは lease を環境変数 `BREZEL_CONNECTOR_LEASE` として受け取る。`service.go:447-456`。gateway の host が `AllowOut` に自動で加わる（`service.go:384-386`）。
- 要求ごとに署名、期限、sandbox が `running` であること、connector がその sandbox に付いていることを確かめる。`broker.go:120-148`（`Verify`）、`260-276`（`authorizeCurrentState`）。
- 秘密は gateway の外で解決して上流に付ける。`broker.go:197-258`（`proxy`）。method と path を絞り、`Authorization` を上書きし、使い終わった秘密は zero にし、応答に秘密がそのまま出たら `[REDACTED]` に置き換える。request と response は 16 MiB まで buffer する。
- 上流への接続は proxy を使わず redirect を追わず、DNS の解決後にあて先の address を調べてから接続する。loopback、link-local、multicast、既知の metadata の address 3 個（`broker.go:428`）は常に拒む。private の address は connector の設定に従い、常に拒むわけでは無い。connector の `allow_private_network` が false のときは拒み、true のときは許す（`broker.go:88`、`395-432`。`B/internal/domain/types.go:167`）。この項目の既定値は false なので、既定では拒み、明示的に設定したときだけ許す（`B/spec/v1alpha1/connector.schema.json:41`）。`B/docs/decisions/0003-connector-lease-preview.md:27-29` に同じことが書かれている（「Private address space needs an explicit connector setting; loopback, link-local, and known metadata addresses remain blocked.」）。試験は `B/internal/connector/broker_test.go:176-191`。
- 秘密の読み出しは保護された file だけ。`broker.go:363-393`（`FileResolver`）、`B/internal/securefile/securefile.go`（0400 か 0600、所有者一致、hard link が 1 つ、symlink を追わない）。
- 試験: `B/internal/httpapi/server_test.go:1536-1570`（lease と上流の秘密が永続状態に含まれないこと）。
- 限界（`B/docs/decisions/0003`、`THREAT_MODEL.md` に明記）: 更新は bearer のみで、要求者が元の sandbox であることを証明しない。盗まれた lease は sandbox が `running` の間は更新できる。streaming の応答は無い。file resolver は単一 host の開発用で、vault との連携は後続。connector の status に「資格確認済み」は無い（`service.go:318-321`）。

**(2) Pelway との重なり**: 重なる。

- `docs/adr/0001-ai-identity-and-delegation.md:7`（gateway の資格情報 broker が、task ごとに範囲を絞った短命の token を渡す）
- `docs/technical/v0.7/body/03-ai-bot-runtime.md:111`、`docs/technical/v0.7/body/10-domestic-only.md:45`（連携停止は grant epoch を増やし、broker token と新しい dispatch を拒む）
- `docs/technical/v0.7/body/05-local-dev.md:46`（host の credential store を container に丸ごと mount せず、限定 IPC で仲介）
- #190（資格情報ブローカーとボールト連携。OPEN）、`docs/research/oss-agent-execution-and-safety.md:143-158`（OpenBao は将来の候補）
- `docs/adr/0008-llm-provider-and-byok.md:9`、`:14-17`（BYOK は tenant 単位で契約者の責任）

**(3) 推奨**: 一部借りる。

- 借りるのは 4 つ。(a) 秘密は gateway の外に置き、ゲストには project、sandbox、connector の revision、期限、nonce に結んだ署名付き lease だけ渡すこと。渡し方の経路はここでは決めず、#190 で扱う。(b) 要求ごとに現在の状態を確かめてから注入すること。(c) gateway が上流の method、path、あて先（DNS の解決後の IP）を絞り、応答の中の秘密を消すこと。(d) broker が無ければ接続付きの sandbox を作らないこと。
- 借りないのは 3 つ。bearer で更新する形そのもの（Brezel 自身が限界と書いている）。file resolver（vault との連携は #190 の対象）。lease を環境変数で渡す形。ADR-0013 の「環境変数の継承規則」は、Pelway の秘密を許可リストに載せられないとし、拒否する名前を資格情報 broker のトークンの名前から導くとしている。したがって broker の token や lease を許可リストへ載せる選択肢は外す。資格情報を sandbox へ届ける経路の設計は #190 で扱う。
- ADR-0008 との関係: connector の鍵が tenant の BYOK か Pelway 本体の鍵かで、保管の主体と監査の帰属が変わる。この分担は #190 で整理する。
- 行き先: #190。

### 3.8 テナント所有権を先に解決し、ブラウザに提供元の ID や token を渡さない

**(1) Brezel の実装**

Brezel 本体:

- 認証と認可を別々の結果で返す。`B/internal/httpapi/server.go:59-64`（`Authorizer`）。実装は `B/internal/access/policy.go:117-131`。token は SHA-256 の digest だけで保持し、定数時間で比べ、project の allowlist と突き合わせる。401 と 403 を分ける（`server.go:1083-1114`）。
- 操作ごとに project の範囲で引き直す。`guest.go:237-311`（`acquireGuestOperation`）。許可の引き渡しは process の中だけの要素で、bearer の資格ではない（`B/internal/node/dataplane.go:39-58`、`126-137`）。
- 公開する view から提供元の ID を外す。`server.go:891-912`（`sandboxView` は backend ID、node ID、route ID、generation を出さない）、`940-953`（`connectorView` は `CredentialRef` を出さない）。
- preview の要求と応答で内部の header を落とす。ブラウザからの要求をゲストへ送るときに、Cookie、Forwarded、Origin、Referer、X-Forwarded-For、X-Forwarded-Host、X-Forwarded-Proto の 7 個を除く（`server.go:283-285`）。`X-Forwarded-` で始まる名前を一律に除くのではなく、X-Forwarded-For・X-Forwarded-Host・X-Forwarded-Proto の 3 名だけを名前を指定して除く。ゲストからの応答をブラウザへ返すときに `set-cookie`、`proxy-authorization`、`x-access-token` などを除く（`server.go:471-491` の `copyResponseHeaders`）。
- 試験: `B/internal/httpapi/server_test.go:1660`、`:1385`。
- 限界: 開発用の `trustedOperatorToken` は 1 つの token ですべての project を許す（`server.go:66-71`。明示的な switch のときだけ）。

統合層（「顧客向けの ID から所有権を解決し、それから提供元の ID に解決する」のはこちら）:

- すべての操作は、はじめに顧客向けの ID を tenant の範囲で引く。`I/internal/controlapi/native_sandboxes.go:612-628`（`ownedSandbox`）、`1020-1034`（`actionableSandbox`）。引けなければ 404。
- 応答に出すのは InferCrane の ID と状態だけで、Brezel の project、workspace、sandbox の ID は出さない。`630-654`（`nativeSandboxResponse`）。
- 提供元の実行 ID と event ID を InferCrane の範囲の ID に置き換える。`801-803`、`956`。
- receipt は digest、署名の有無、key ID、状態、環境 revision、assurance だけ取り出す。`I/internal/brezelsandbox/client.go:645-686`。型の注釈に「must never be returned from InferCrane's customer API」（`I/internal/sandboxprovider/provider.go:144-150`、`216-222`、`245-255`）。
- すべての endpoint を認証で包む。`I/internal/controlapi/api.go:602-617`。

**(2) Pelway との重なり**: 一部重なる。所有権の解決は重なる。提供元の ID を渡さないことは新規。

- `docs/adr/0005-postgres-row-level-security.md:7`（テナントの分離を RLS でも行う）
- `docs/technical/v0.7/body/03-ai-bot-runtime.md:111`、`docs/adr/0001-ai-identity-and-delegation.md:7`
- #184 は supervisor の分離と提供元の界面だけで、外部の提供元を使うときの ID の間接層は書いていない。

**(3) 推奨**: 借りる。

- 借りるのは 2 つ。(a) 提供元の ID、token、内部の address を Pelway 側の ID の後ろに置き、すべての操作ではじめに所有権を解決してから提供元の ID に解決すること。応答、log、監査に提供元の ID を出さないこと。(b) 資格情報の認証と認可を別々の結果にすること。
- 理由: (a) は、別の tenant の資源への誤操作と、外部の提供元での tenant をまたぐ関連付けとを抑えるために借りる。呼び出し側が扱う ID を Pelway 側の ID に限り、応答、log、監査に提供元の ID、token、内部の address を出さなければ、呼び出し側が提供元の ID を組み立てて別の tenant の資源を指す経路が減り、外部の提供元側で、顧客が知っている ID を手がかりに操作をまたいで tenant を結び付けて見られることも減る。すべての操作ではじめに所有権を解決し、引けなければ 404 で返す（上の (1)）ことで、呼び出し側が提供元の ID を指定して認可より先に処理させる経路を仕組みから外せる。所有権を操作ごとに引き直す点は、ADR-0005 がテナントの分離を RLS でも行う方針（上の (2)）と同じ向きである。(b) は、監査で「資格情報が有効であること」と「その tenant や操作が許されること」を混同しないために借りる。認証の失敗（401）と認可の拒否（403）を別々の結果で返すと、監査の記録でどちらで止まったかを読み分けられる。外部の提供元を使うかどうかは #184 の対象外のままで、これらは間接層を入れたときの効き方の見込みであって、確認された効果ではない。
- 行き先: #184。提供元が外部のときの ID の間接層として、提供元インターフェースの要件に足す。外部の提供元を使うかどうかは #184 の対象外のままなので、その判断と並べて hatai に見てもらう。

### 3.9 bounded commands と preview lease の再仲介

**(1) Brezel の実装**

bounded commands:

- PTY と stdin は無い（§3.4）。上限は command の時間が 1 時間、出力が 64 MiB（`B/internal/service/guest.go:23-28`）、要求の本文が 1 MiB（`B/internal/httpapi/server.go:31`）。
- lease は 30 秒から 900 秒で、既定は 300 秒。`B/internal/httpapi/server.go:213-253`。token は 32 byte の乱数（`459-469`）。lease は memory の中だけで、process の再起動で消える。
- preview の要求ごとに状態、期限、quota を確かめ直す。`B/internal/service/port.go:54-91`（`RoundTripPort`）。許可の引き渡しの期限は「今から 5 分」と sandbox の期限の早いほう（`guest.go:212-215`）。
- WebSocket の preview は 501（`server.go:256-259`）。browser の CDP だけは別の lease（30 秒から 300 秒、`305-388`）で、上限は 5 分（`B/internal/service/port.go:14`）。
- node への操作は 1 回限りで 30 秒の能力（`B/internal/node/capability.go:23`）。使い切りは `B/internal/node/replay.go`、操作の lease は `B/internal/nodeledger/ledger.go:417`（`AcquireOperation`）。

preview の再仲介は統合層:

- 提供元の lease path は server の中に置き、browser には無関係の token を渡す。`I/internal/controlapi/sandbox_previews.go:15-65`（`SandboxPreviewBroker`）。
- 顧客が受け取る URL は InferCrane 自身の path。`I/internal/controlapi/native_sandboxes.go:904-942`。
- proxy は認証済みの要求で tenant、`running`、lease を確かめてから提供元に渡す。`975-1018`。method は GET と HEAD だけ、`..` を拒み、応答の header は allowlist だけ通す（`I/internal/brezelsandbox/client.go:559-614`）。

**(2) Pelway との重なり**: 一部重なる。

- `docs/technical.md:160-211`（ツール実行系の堅牢化チェックリスト。出力と履歴の上限、寿命の上限、timeout と取消）
- `docs/technical/v0.7/body/13-operational-defaults.md:93`（X01。開始資格は 5 秒で 1 回限り）、`docs/technical/v0.7/body/03-ai-bot-runtime.md:78-80`（手順 6 から 8）
- `docs/technical/v0.7/body/11-integrations.md:46`（cursor の期限切れや切断で再 submit しない）
- 「作業を見る」は `docs/technical/v0.7/body/03-ai-bot-runtime.md:129-131`（数秒おきの静止画と手順 log）。sandbox の中の HTTP service を人が見る preview の要件は無い。

**(3) 推奨**: 分ける。

- bounded commands は借りる。PTY なし、時間と出力の上限、期限、要求ごとの再確認を、提供元インターフェースの「コマンド実行」の能力条件にする。行き先は #184。正本はチェックリストに既にあるので、上限の値を参照として足す。
- preview の再仲介は借りない。理由: Pelway の「作業を見る」は静止画で、preview の要件が無い。将来 preview を入れるときの設計例として、このレポートに残すだけ。行き先は無し。

## 4. 9概念の外に見つかった設計判断

| 設計判断 | Brezel の実装 | Pelway との重なり | 推奨と行き先 |
|---|---|---|---|
| 隔離基盤を製品独自の契約の後ろに置く | `B/internal/backend/backend.go:26-40`（`Capabilities`）、`:142-153`（`Backend`）、`:169-195`（`Preflight`）。敵対的コードの隔離を宣言しない backend では service が起動しない（`service.go:132-134`）。統合層も同じ形（`I/internal/sandboxprovider/provider.go:257-273`） | #184 の「提供元を差し替えるためのインターフェース境界」 | 借りる。能力の宣言と、揃わなければ操作を受け付けない入口。#184 |
| 分からない状態を `running` に読み替えない | `B/internal/domain/types.go:18`（`SandboxUnknown`）。作成の確認が取れなければ `unknown`（`service.go:531-547`）。統合層は未知の状態を `unknown` にし、後始末が済まないときは `cleanup_pending` を状態として持つ（`I/internal/controlapi/native_sandboxes.go:656-663`、`203-245`） | `docs/technical/v0.7/body/03-ai-bot-runtime.md:95`（未送信、送信済み、結果不明の区別） | 規則は借りない。`cleanup_pending` を状態として見せる形は #184 で状態遷移を決めるときの参照 |
| 破壊的な操作の前に後始末の意図を永続化する | `service.go:1720-1748`（`beginExpirationLocked`）。統合層の作成は、途中で失敗したら同じ冪等 key から派生した key で後始末をする（`I/internal/controlapi/native_sandboxes.go:354-429`） | `docs/technical/v0.7/body/13-operational-defaults.md:37-39`（R05 から R07）、`:48`（R16） | 借りる。作成の失敗を補償で閉じ、閉じなければ `cleanup_pending` で見せたままにする。#184 |
| 冪等 key を要求の digest に結ぶ | `service.go:2126-2132`（`requireIdempotencyDigest`）。同じ key で別の本文は 409 | `03-ai-bot-runtime.md:164` | 借りない。ADR と 03 に既にある |
| 1 操作限りの短命の能力 | `B/internal/node/capability.go` | `docs/technical/v0.7/body/13-operational-defaults.md:93`（X01。5 秒で 1 回限り） | 借りない。Pelway の 5 秒のほうが厳しい |
| 使い終わった sandbox を別の顧客に回さない | `B/internal/backend/warm/pool.go`、`B/docs/THREAT_MODEL.md`「Warm capacity」 | `docs/technical.md:74`（実行環境を会社間で使い回さない） | 借りない。方針は既にある |

## 5. 主張と実装の食い違い（所見）

Brezel と InferCrane 側の所見。Pelway の採否には影響しないが、借りるときの注意になる。

1. **schema と実装の revision ID が合わない**。`B/spec/v1alpha1/sandbox.schema.json` は `environment_revision` を `^envr_[a-f0-9]{64}$` にするが、`B/internal/service/service.go:2217-2223` の `revisionID` は sha256 の先頭 24 hex を使う。`B/spec/schema_test.go` は JSON の重複 key だけを検査し、pattern と実装の一致は見ていない。
2. **環境の主張は目標の記述**。`B/docs/ARCHITECTURE.md`「Environment and image」は「In the target architecture」として「a sandbox always launches a resolved digest」と書く。現行は template 名を受け取り、`ImageDigest` は省略できる（`B/internal/domain/types.go:72`）。
3. **脅威モデルの記述に未実装がある**。`B/docs/THREAT_MODEL.md`「Network and credential boundary」は gateway が rate と concurrency の上限を課すと書くが、`B/internal/connector/broker.go` には byte 数の上限しか無い。ADR 0003 と `ARCHITECTURE.md` は同じものを private profile の要件（未着手）としている。
4. **確認した経路に egress の遮断を検証する手順が無かった**。要求の組立てを確認する単体試験はある。パケットが実際に遮断されることは未確認（§3.2）。
5. **host の firewall はゲストの egress を許す**（§3.2）。
6. **connector に「資格確認済み」の状態は無い**。`service.go:318-321` の status は `registered_unenforced` か `broker_configured_unqualified`。
7. **パッチの枚数**。`B/docs/ARTIFACT-SUPPLY-CHAIN.md` は「the 23 local patches」と書くが、`B/third_party/e2b-runtime/patches/` と `B/deploy/single-host/engine.lock` の digest は 24 である。
8. **Issue 本文の前提との差**。スター数は 2026-12-11 11:29 JST の `gh api` で 3 だった（Issue 本文は 1）。SDK は tag `sdk-v0.1.1` を確認した。docs.infercrane.com は Scaleway での確認を "production tuple" と呼ぶが、「private-tenant CPU preview」であることは Brezel の `B/docs/STATUS.md` と同じで、依存不採用の前提は変わらない。
9. **統合ページの主張の多くは Brezel のリポジトリに無い**。usage ledger、承認済みの template、所有権の解決、preview の再仲介は `I/` の実装である。

Pelway の文書とコードの不一致は、今回読んだ範囲では新しく見つからなかった。

## 6. 判断の記録

- **監査対象の拡大**。§0 の 3 番目の事実（統合層に実装があること）に気づき、調査スレッドで統合コードを読むかどうかを質問した（2026-12-11 11:57 JST 頃）。選択肢は「統合コードも読む」「brezel のみで未確認」「未確認とし追跡 Issue を提案」の 3 つで、回答は「統合コードも読む」だった。それに従って `I/` を読んだ。回答はスレッド上のもので、この Issue のコメントには残っていない。
- **`needs-human` ラベル**。2026-12-11 11:57 JST に付いた。調査担当は付けていない。時刻は上の質問を出したときに一致する。質問には回答があり、回答に従って再開したので判断待ちでは無い。ラベルを外す主体は人間（`docs/agents/triage-labels.md:26` の「Human, after deciding」）なので、調査担当は外していない。hatai か指揮役が判断する。
- **脆弱性の疑い**。§5 の所見は、Brezel と InferCrane の公開リポジトリと公開文書の読解に基づく。確認した限りでは、攻撃の手順にはならず、Brezel 自身が公開文書に認めている設計上の境界を超えない。Pelway のコードの不具合では無い。Brezel 側への報告は本 Issue の対象外で、行っていない。公開を差し支えないと判断して載せたが、hatai が公開を望まない項目があればコメントから外す。
- **中断**。2026-12-11 12:07 JST に provider の利用制限で中断し、15:11 JST に再開した。再開後は展開済みの同じ tarball を読み、再取得していない。

## 7. 報告の読み取り

- 期待: 9概念のそれぞれに、Brezel の実装（コードで確認）、Pelway との重なり、借りる・借りないの推奨と行き先がそろっている
- 実際: 本レポート
- 対象: infercrane/brezel、infercrane/infercrane の統合層、Pelway の技術仕様と ADR
- 場所: GitHub（hatai/Pelway#1138、infercrane/brezel、infercrane/infercrane、docs.infercrane.com）
- 版: §0 の表。Pelway 側は `23e1bae401547a085780af3fe0dba02f9f925738`
- 時刻: 2026-12-11 11:27 JST に着手。11:57 JST に質問。12:07 JST に中断。15:11 JST に再開
- 頻度: 該当なし（不具合では無い）
- 回帰か: 該当なし
- 最後に動いた版: 該当なし
- 重さ: 該当なし（不具合では無い。設計材料の不足で、現状の動作への影響は無い）
- 症状: 該当なし
- 修正済みか: 該当なし。Pelway の git log、Issue、PR を `Brezel` で探すと #1138 だけだった。`docs/` に Brezel、boat.dev、infercrane の言及は無かった
- 再現: 該当なし。外部コードは実行していない
- 根本原因: 該当なし
- 修正案: 該当なし（実装はしない）。借りる概念の行き先は §1 と §3

## 8. 未解決の問い

調査の終わりに hatai の判断を要するものとして挙げた 5 つ。このうち 1 と 3 は、Issue #1138 の hatai の決定コメント（https://github.com/hatai/Pelway/issues/1138#issuecomment-7616747794 。2026-12-11 に投稿）で決まった。2・4・5 は同コメントで「着手時判断として残すもの」に挙げられていて、未解決のままである。§1 の推奨と各行き先は調査時点の記録として、この報告では書き換えていない。

1. 借りる概念の最終選定（§1 の表）。決定: §1 の推奨どおり承認された。承認は設計材料としての選定であって、実装着手の許可ではない。Brezel の依存不採用と boat.dev 対象外の前提も変わらない。
2. 概念 3 の standby を入れるか。使い捨て container のままでは要らない。
3. 概念 5 の (b)(c) の文書の書式を新規 Issue にするか、#184・#210 の PR に含めるか。決定: Issue #1147（新規起票）で扱う。
4. 概念 8 の提供元の ID の間接層は、外部の提供元を使うかどうかの判断（#184 の対象外）と並べて決める必要がある。先に間接層だけ決めるか。
5. 概念 7 の資格情報を sandbox へ届ける経路。2 つに分ける。ADR-0013 の「環境変数の継承規則」が定めるのは、子プロセスへ渡す環境変数を許可リストに載っているものだけにすることと、Pelway の秘密はその許可リストに入れられないことである（拒否する名前は資格情報 broker のトークンの名前から導く）。これにより、broker の token や lease を継承の許可リストへ載せる選択肢は外れる。一方、短命の lease を sandbox に渡す経路そのものは ADR-0013 では決まっていない。環境変数で渡す形を採るかどうかは #190 で保管主体と一緒に判断する。決定コメントは環境変数を既定にしないことを推奨している。

調査側で確かめられなかったもの。

- engine がパケットを落とす実装（§3.2）。実行していないので未確認。engine 側（upstream の E2B Runtime と `B/third_party/e2b-runtime/patches/`）に遮断の実装とその試験があるかは読んでいない。パッチ 24 枚の名前に egress や network は無い。
- `B/internal/node/relay_server.go` と `relay_client.go` の再接続の詳細。`AcquireOperation` と `ReplayCache` は読んだが、relay 経由のコマンドの再接続が in-process の `recoverGuestProcess` と同じかは読んでいない。
- infercrane/infercrane の認証 (`a.auth`) の中身と、`managedsandbox/reconciler.go` の `cleanup_pending` の回収。未確認。

## 9. 使ったスキル

- `investigate-bug`
- `write-pull-request`（報告の Draft PR を出すときと、PR 本文の更新）
- `receiving-code-review`（PR #1144 の review round 1 の指摘を確かめて直すとき）
