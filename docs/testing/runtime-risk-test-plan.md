# ランタイムのリスク別テスト計画

状態：提案。ここでいうランタイムは、Bot の実行を受け持つ server、runner、gateway、ツール中継、タスクごとの sandbox を指す。この文書は、実装 Issue がどのリスクをどの振る舞いで検証するかをそろえるための分類である。テストコードの実装記録ではなく、個々の試験が実施済みであることや合格したことも示さない。

## 対象外

- テストコードの実装と CI への組み込み。実装 Issue はこの分類を使って観点を引き、テストと検査は各 Issue で行う。
- v0.7 本文の仕様変更。仕様そのものを変える必要が出たときは、この分類ではなく該当する仕様の Issue で扱う。

## 使い方

- ランタイムの振る舞いを変える Issue は、受け入れ条件または PR 本文で、対応する分類 ID を明示する。
- 1 つのテストが複数のリスクにまたがるときは、失敗したときに最初に切り分けるリスクの分類へ置く。ほかの分類は備考に書く。
- 表に無いリスクを見つけたときは行を足す。行を足すときは、観点、期待する振る舞い、対応する PRD 受け入れ条件または ADR を同時に書く。分類 ID は追加後に変えない。
- Rakazo のテスト名は分類の出発点である。Pelway が Rakazo と同じ実装、同じ承認境界、同じ共有スペースの方式を採るという意味ではない。

## リスク別テスト分類

| 分類 ID | 観点 | 期待する振る舞い | 対応する PRD 受け入れ条件／ADR | Rakazo の出発点 |
|---|---|---|---|---|
| RR-01 | 効果の冪等性 | 提供元が冪等 key を持つ操作は logical operation とその key に結び付け、runner の再試行、queue の再配信、at-least-once delivery で同じ副作用を 2 回起こさない。model call ID や provider tool-call ID など実行試行に紐づく ID の再利用を、副作用の同一性に使わない。提供元が key や照会を持たない場合は、Pelway 内の二重 dispatch 防止と自動再送禁止だけを保証し、外部副作用の完全な冪等性を主張しない。結果を保存できないまま中断した操作は、勝手に再送せず結果不明へ移す。 | [PRD C2・C3](../prd.md)、[ADR 0016](../adr/0016-external-email-sending.md) | `executor-effect-idempotency` |
| RR-02 | 結果不明の停止と照合 | 開始受理後の応答断、実行所有者の喪失、永続化結果の不明は `outcome_unknown` にする。自動再送、開始資格の再発行、別 ID での迂回をしない。発生直後に権限のある人の判断待ち一覧へ出し、経過時間を表示する。照会できる提供元では、その表示を残したまま読み取り照合だけを 0 分、5 分、15 分で行い、照会できない提供元では直ちに人の確認待ちにする。通常は技術的な未実行の確証または有効な冪等保証がある場合だけ再承認へ戻す。デモの外部メールに限り、承認者が受信者へ未着を確認し、二重送信のおそれを確定前に示した上で未送信を確定できる。その場合も前の承認は使わず、カードの版を上げて新しい承認を求める。 | [PRD C3](../prd.md)、[ADR 0015](../adr/0015-inspection-gate-fail-closed.md)、[ADR 0016](../adr/0016-external-email-sending.md) | `executor-effect-idempotency` |
| RR-03 | 中断・再開（チェックポイント） | checkpoint には完了した手順、未完了の手順、operation の結果、成果物参照を保存する。再開は未完了の手順から始め、成功済みの外部操作を再実行しない。checkpoint が無い、古い、または壊れているときは、それを未実行の証拠にせず、対象操作を保留する。承認待ちは承認が有効な間は待機を再開する。開始受理済みで結果不明の operation は、復旧後に元の副作用を起こす外部呼び出しを 0 回とし、読み取り照会と記録の照合だけを行う。 | [PRD C1・C2](../prd.md) | `executor-computer-checkpoint`、`executor-secret-pi` |
| RR-04 | 固定承認と版 | 操作 snapshot、承認 decision、承認版を固定する。本文、宛先、添付、payload が変わったら古い承認を使えない。承認済み操作の再開は固定済み payload と 1 回分の開始資格に限り、取消 commit が確定した後や、承認後に対象が変わった後は適用しない。dispatch 予約と開始資格発行のどちらも済んでいない段階で中断した承認済みの効果を新しい実行試行へ引き継ぐときは、承認が有効なら同じ効果を 1 回だけ実行し、再度の承認待ちにしない。開始資格の発行後に期限を超えて復旧した場合は、その資格による開始を 0 回とし、資格を再発行しない。 | [PRD B1・B2](../prd.md)、[ADR 0002](../adr/0002-designated-approver-and-expiry.md)、[ADR 0009](../adr/0009-hybrid-approval-with-preapproved-types.md)、[ADR 0015](../adr/0015-inspection-gate-fail-closed.md) | `executor-readonly-approval`、`executor-approval-replay`、`executor-approval-pi` |
| RR-05 | 取消・期限・権限失効の競合 | 取消 commit の後は新しい内部開始受理を拒否する。開始受理済みの操作は停止を試みるが、撤回を保証せず、結果を別の記録として保持する。承認期限切れ、資格リース失効、権限取消は新規 dispatch を止める。これらの事実は未送信の証明にしない。 | [PRD B3・B4・C3](../prd.md)、[ADR 0002](../adr/0002-designated-approver-and-expiry.md)、[ADR 0017](../adr/0017-credential-broker-vault.md) | `executor-readonly-approval`、`executor-backup-start` |
| RR-06 | 秘密の出所 | 資格情報は資格情報ブローカーとボールトから、scope を絞った資格リースとして使う。共有の実行環境で OS、ブラウザ、CLI のサインイン状態を共用しない。モデルや Bot には資格情報の値を渡さず、利用する項目と宛先の範囲は資格リースの scope で固定する。ページの origin が一致しない要求は拒否し、拒否時に URL を繰り返さない。 | [ADR 0001](../adr/0001-ai-identity-and-delegation.md)、[ADR 0017](../adr/0017-credential-broker-vault.md) | `executor-secret-origin` |
| RR-07 | ログイン情報の秘匿 | 生の資格情報をモデルへの入力、shell やファイルの出力、ブラウザのタイトル、成果物、ログ、監査へ出さない。以前の run で使った秘密も後の run で隠す。モデルが秘密を書き写した場合も同じく隠す。 | [ADR 0007](../adr/0007-signed-audit-checkpoints.md)、[ADR 0017](../adr/0017-credential-broker-vault.md) | `executor-login-redaction` |
| RR-08 | ワンタイムコードと対話式サインイン | 共有作業環境で、資格リースまたはブローカー注入で扱えず対話式サインインしかないサービスは、コードの入力を求めずに利用を止める。サインイン画面への入力を自動化しても、この制限を回避したことにしない。専用カードによるコード入力は承認済みの製品仕様として扱わない。利用できない理由を人に示し、コードを Bot、モデル、ログへ出さない。私有の作業環境における利用者個人のサインインはこの行の対象外とする。 | [ADR 0017](../adr/0017-credential-broker-vault.md) | `executor-one-time-code` |
| RR-09 | 秘密の漏洩系（発言の出口検査） | Bot の発言本文と添付を、チャンネルへ保存・配信する前に検査する。資格情報らしき文字列、実行スクリプト、内部制御タグを含む発言は投稿を止める。検出の詳細は権限のある人の画面にだけ出し、Bot へは汎用の差し戻しだけを返す。 | [ADR 0003](../adr/0003-audience-bound-agent-output.md)、[ADR 0009](../adr/0009-hybrid-approval-with-preapproved-types.md)、[ADR 0015](../adr/0015-inspection-gate-fail-closed.md) | なし（CircleChat の reply-guard を出発点にした Pelway 固有の観点） |
| RR-10 | 読み取り専用時の承認 | 宣言済みの読み取りは、許可された範囲内なら承認なしで実行できる。読み取りという名前の書き込み、段階が未定の操作、宣言と違う操作は fail-closed で止める。承認前に効果を実行しない。同じ run で拒否された操作を引数を変えてすぐ再実行しない。 | [ADR 0004](../adr/0004-declared-action-tiers.md)、[ADR 0009](../adr/0009-hybrid-approval-with-preapproved-types.md)、[ADR 0015](../adr/0015-inspection-gate-fail-closed.md) | `executor-readonly-approval` |
| RR-11 | 退場したメンバーと権限の交差 | 依頼者がスペースやワークスペースを去った run は開始前に取り消し、その人のアカウントを使わない。実行に使う権限は、依頼者が委ねた権限と AI の役割の権限が重なる範囲に限定し、dispatch と投稿の直前に再検査する。 | [PRD B3](../prd.md)、[ADR 0001](../adr/0001-ai-identity-and-delegation.md)、[ADR 0003](../adr/0003-audience-bound-agent-output.md)、[ADR 0017](../adr/0017-credential-broker-vault.md) | `executor-departed-member` |
| RR-12 | 共有スペースでの発言者と閲覧境界 | 共有スペースでは、プロンプトと実行記録で各発言の書き手を区別する。ほかのメンバーの発言を、現在の依頼者の権限や指示へ昇格させない。チャンネルや共有スペースから起動した run は、その場所で見える発言だけを履歴に使い、私有メッセージ、私有ツール結果、私有カタログを読まない。個人が接続した外部アカウントやチャットアプリは、その人の権限に結び付け、ほかのメンバーの run から使わない。共有スペースでログイン状態を共用しない。 | [ADR 0001](../adr/0001-ai-identity-and-delegation.md)、[ADR 0003](../adr/0003-audience-bound-agent-output.md)、[ADR 0017](../adr/0017-credential-broker-vault.md) | `executor-shared-space-authors`、`executor-team-chat-sender` |
| RR-13 | ホストの安全装置 | task sandbox は外部 network への経路を持たない。egress gateway だけが外部へ出られる。gateway の停止、network 接続の欠落、規則どおりに作られていない状態では外部通信を許可したことにしない。DNS、IPv6、proxy 環境変数、直接 IP を使った迂回も試す。 | [ADR 0015](../adr/0015-inspection-gate-fail-closed.md)（fail-closed の意味論。方式の正本は技術仕様 §4） | なし（Paddock と BotBox を出発点にした Pelway 固有の観点） |
| RR-14 | ループガードとプロセス終了 | 同じ拒否や同じ応答を繰り返す tool call を打ち切り、終了しないプロセスが実行資源を占有しないようにする。出力、履歴、プロセス寿命に上限を付け、上限に達した呼び出しは成功として確定しない。残留プロセスが再開後の実行へ干渉しない。 | [PRD C4](../prd.md)（停止表示）、[ADR 0011](../adr/0011-routine-safety-limits.md)（ルーティンの連続失敗） | `executor-loop-guard` |
| RR-15 | 外部コンテンツと指示境界 | Web ページ、メール、ツール結果に書かれた文章を、人の依頼や承認として扱わない。外部の文章に宛先や操作内容を決めさせず、外部文面だけを根拠にした宛先へ自動送信しない。型一致の判定は Pelway 内で組み立てた内容に対して行い、外部の文面をそのまま判定の入力にしない。外部コンテンツを読んだ後の書き込みでは、現在の権限と承認を再検査する。 | [ADR 0003](../adr/0003-audience-bound-agent-output.md)、[ADR 0009](../adr/0009-hybrid-approval-with-preapproved-types.md)、[ADR 0015](../adr/0015-inspection-gate-fail-closed.md) | `executor-readonly-approval` |
| RR-16 | 監査と証跡 | 承認、却下、失効、取り下げ、実行結果を追記専用の監査へ残す。監査と輸出には本文、ツール引数、秘密を残さず、hash と識別子で対象を追跡する。輸出が at-least-once でも event ID で重複を排除できる。 | [ADR 0007](../adr/0007-signed-audit-checkpoints.md)、[ADR 0009](../adr/0009-hybrid-approval-with-preapproved-types.md) | なし（Pelway 固有の観点） |
| RR-17 | モデル停止と利用上限 | LLM の停止、モデル接続の失効、利用上限への到達では、タスクを止まっているにして理由を会話と判断待ちの一覧へ出す。成功として報告しない。ルーティンの連続失敗は制限回数で自動停止し、人の確認なしに再開しない。 | [PRD C4](../prd.md)、[ADR 0011](../adr/0011-routine-safety-limits.md) | `executor-model-credits`、`executor-routine-failure` |
| RR-18 | 提供元の能力と冪等条件 | Adapter は操作ごとの読み取り、書き込み、送信、取消、停止、結果照会、冪等 key の名前空間と保持期限を宣言する。提供元が冪等保証や照会を持たない場合は、Pelway 内の二重 dispatch 防止だけを保証し、外部更新の再送は原則保留する。 | [PRD C3](../prd.md)、[ADR 0004](../adr/0004-declared-action-tiers.md)（操作段階の宣言） | `executor-effect-idempotency`、`executor-mcp-session` |
| RR-19 | 担当交代と引き継ぎ | 引き継ぎ欄に決定の中身と決めた人・時刻、送信内容、現在の状態、残作業、誰の判断待ちかを残す。担当交代だけで機密ファイルや外部アカウントの権限を増やさない。前の担当が AI だったときも、新しい担当が権限の範囲で作業途中のファイルと手順の記録へたどり着ける。未決の判断待ちは新しい判断者へ付け替えられる。 | [PRD A1〜A4](../prd.md)、[ADR 0001](../adr/0001-ai-identity-and-delegation.md) | `executor-departed-member`、`executor-shared-space-authors` |
| RR-20 | 宛先の同一性判定（registrable domain） | Web の宛先は、正規化したホスト名から [ADR 0018](../adr/0018-public-suffix-list-registrable-domain.md) の crate で求めた registrable domain どうしで比べる。国別の規則（`a.example.co.jp` と `b.example.co.jp`、`www.example.com` と `example.com` は同じ宛先、`example-a.co.jp` と `example-b.co.jp` は別の宛先）、ワイルドカードと例外の規則（`www.city.kobe.jp` と `city.kobe.jp` は同じ宛先、`x.a.kobe.jp` と `a.kobe.jp` は比べない）、共有ホストのテナント分離（`a.github.io` と `b.github.io` は別の宛先）を確かめる。大文字小文字、末尾の点、国際化ドメイン名の ASCII 形、リストに載っていない TLD も試す。IP アドレスを直接書いた URL、利用者情報（`user@`）を含む URL、解析できない URL は宛先として認めず、新規の宛先として承認へ回さずに拒否する。registrable domain が求まらないホストは、既知の宛先と同じだと判断せず、新規の宛先として扱う。テナントがホスト名に現れない共有ホストでは、テナントを特定できない要求を新規の宛先にする。crate の版を上げたときは同じ入力で判定が変わっていないことを確かめる。 | [ADR 0018](../adr/0018-public-suffix-list-registrable-domain.md)、[ADR 0015](../adr/0015-inspection-gate-fail-closed.md)、[技術仕様 v0.7 の 03](../technical/v0.7/body/03-ai-bot-runtime.md#ch03-outbound-destination) | なし（Pelway 固有の観点） |

## Rakazo の分類から外したもの

Rakazo の `packages/adapters/src/runs/executor` には、今回の表へそのまま写さなかったテスト名もある。`executor-recent-turn-images` と `executor-user-progress` は、Pelway のリスク分類というより Rakazo の UI・進捗表示の実装単位に近いため外した。`executor-team-chat-sender` は、チャンネルから起動した run が私有メッセージや私有ツール結果を読めないことの試験なので RR-12 へ畳み込んだ。`executor-oauth-retire` は RR-06 と RR-11 の資格リース失効へ、`executor-backup-start` は RR-03 と RR-05 の中断・再開と取消競合へ畳み込んだ。`executor-secret-pi` の Pi はランタイム名で、秘密入力待ちの中断が完了扱いにならないことの試験なので RR-03 へ畳み込んだ。`executor-approval-pi` は、承認済みの効果を新しい tool call で 1 回だけ再開することの試験なので RR-04 へ畳み込んだ。

## 出典と対応付け

- Rakazo（elie222/rakazo、Apache-2.0）の [`packages/adapters/src/runs/executor`](https://github.com/elie222/rakazo/tree/ed5775f18219387c9f31d97cae4e241a1c96ea2e/packages/adapters/src/runs/executor) のテスト名。確認した commit は `ed5775f18219387c9f31d97cae4e241a1c96ea2e`。Rakazo の [AGENTS.md](https://github.com/elie222/rakazo/blob/ed5775f18219387c9f31d97cae4e241a1c96ea2e/AGENTS.md) は、配信が at-least-once なので副作用を冪等にすると明示している。
- Rakazo の製品とスペースの方式は [競合調査の Rakazo](../competitors/rakazo.md) を参照する。Pelway は共有スペースでのサインイン共有を採らない。違いは [ADR 0017](../adr/0017-credential-broker-vault.md) に従う。
- PRD の受け入れ条件 A〜C は [PRD](../prd.md) の「MVPの受け入れ条件：引き継ぎ・変更・再開」、結果不明の運用値は [技術仕様 v0.7 の 13](../technical/v0.7/body/13-operational-defaults.md) の X01〜X06、チェックポイントと再開は [技術仕様 v0.7 の 03](../technical/v0.7/body/03-ai-bot-runtime.md) の「実行所有者、再開、引継ぎ、取消」を参照する。
- 発言の出口検査、ツール実行プロセスの上限、ホスト側 egress 制限は [技術・権限・障害時の挙動・原価の設計案](../technical.md) を参照する。この文書の分類を、ランタイムのリスク別テスト分類の正本とする。
