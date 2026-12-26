---
status: accepted
---

# モバイル push 中継は独立した push-gateway に置き、業務内容を載せない起動通知だけを送る

承認依頼などのモバイル push 通知は、本体 API や連携 gateway に持たせず、独立した push-gateway に置く。push-gateway は配送先の解決、APNs（Apple Push Notification service）／FCM（Firebase Cloud Messaging）への接続、再送分類、失効トークンの処理を担う。通知 payload には業務内容を入れない。APNs／FCM の資格情報や暗号化鍵は Pelway サービス運用側のボールトを正本とし、それぞれを使う 1 つのサービスプロセスにだけ注入する。

## 決定

### 構成と責務の分界

- push-gateway は、server・runner・連携 gateway とは別のプロセスかつ別のコンテナとする。モバイル push を有効にする構成では、[ADR 0012](0012-production-topology-single-host.md) の単一ホスト構成に独立した構成要素として加える。
- 連携 gateway は、AI Bot の操作要求に対する権限・承認・外部副作用の検査を担う。push-gateway は業務操作を実行せず、モバイル端末を起こす通知の最終配送だけを担う。責務と資格情報が違うため、両者を同じコンポーネントにしない。
- server は、誰にどの種類の通知を送るか、承認や権限の状態、通知の抑制を決める。通知の配送ジョブは server が通知の判断・監査と同じ transaction で [ADR 0006](0006-db-queue-choice.md) の DB キューへ入れ、runner が取り出して push-gateway を呼ぶ。push-gateway は、通知の対象となった installation を現在の端末トークンとプラットフォームへ解決し、APNs／FCM へ配送する。
- installation は、1 台の端末上のモバイルアプリの登録済みインスタンスとする。モバイルアプリは installation を push-gateway に登録し、端末トークンの回転と失効を push-gateway に伝える。初回登録では、モバイルアプリが生成した installation の公開鍵を認証済みの本体 API へ渡し、server がその公開鍵に結び付いた登録証明を発行する。server は発行のたびに、認証した利用者、会社、installation の公開鍵、登録証明の識別子、期限を自分の正本に記録する。登録証明は短期で一回だけ使える。push-gateway は登録証明のない初回登録を受け付けない。登録証明には利用者 ID、端末トークン、プラットフォームを入れず、会社の識別子を入れる。
- push-gateway の公開経路は、installation の登録、回転、端末からの失効に限る。runner が使う配送と失効確認の経路は公開入口に出さない。公開経路でも [v0.7 04 のテナントの解決](../technical/v0.7/body/04-data-api-realtime.md#ch04-tenant-resolution)と同じく、接続先の host から会社を 1 つに決めてから処理し、決められない要求は拒否する。初回登録では登録証明の会社の識別子が host から決めた会社と一致するときだけ受け付け、回転と失効では installation に記録した会社の識別子と一致するときだけ受け付ける。host と会社の対応表は server と同じく起動時の設定に置く。push-gateway は installation がどの会社かは分かるが、どの利用者かは記録しない。
- push-gateway は、会社ごとのモバイル push の状態（有効または停止）を authority store に持つ。server は、会社のモバイル push の有効化と停止の判断を、その判断と同じ transaction で DB キューへ入れ、runner が push-gateway へ伝える。登録と回転は、有効と記録された会社の installation だけを受け付ける。状態を持たない会社と停止中の会社の登録と回転は拒否し、端末からの失効は変わらず受け付ける。反映は結果整合とし、状態を確かめられないときは拒否側に倒す。復旧では、会社ごとの状態を server の正本から、登録と回転の受け付けを再開するより先に push-gateway へ伝え直す。
- server は端末トークンとプラットフォームを保存せず、不透明な配送 capability だけを扱う。配送 capability は、その installation への配送だけに使える権利証明とし、暗号化と改ざん検知を付ける。push-gateway が発行し、暗号化した部分を server は解読できない。発行のもとになった登録証明の識別子は、改ざん検知の内側に平文で載せ、server が読めるようにする。登録証明の識別子は server が発行時に決める推測できない値で、端末トークンやプラットフォームを写さない。
- installation の登録、回転、失効は、その端末が installation の秘密鍵を持つことを示し、使い回しを防ぐ証明に結び付ける。端末トークンの値だけでは登録も回転も受け付けない。端末証明の具体的な検査とモバイルアプリ側の実装は、モバイルアプリの Issue で決める。
- モバイルアプリは、登録後に受け取った配送 capability を認証済みの本体 API 経由で server に登録する。この登録では installation の公開鍵と、installation の秘密鍵を持つことの証明を示す。server は、その公開鍵が認証した利用者本人の、host から決めた会社と同じ会社の発行記録に残り、期限の切れていない登録証明に結び付いていることを検査する。あわせて、配送 capability に平文で載った登録証明の識別子が、その発行記録の登録証明と一致することを検査してから、その利用者の installation として配送 capability を結び付ける。発行記録のない installation、ほかの利用者やほかの会社の発行記録に残る installation、別の登録証明から発行された配送 capability は結び付けない。server は、どの利用者のどの installation に通知するかの対応と配送 capability だけを持ち、配送 capability の中身は読まない。server が監査に使う installation 参照は、server が発行する不透明な結合 ID とし、push-gateway 内部の installation ID を写さない。すでに登録済みの配送 capability を再利用して登録できないようにする。
- 利用者の除去、ログアウト、紛失端末の無効化では、server は失効の判断と同じ transaction で、その installation の結合を自分の正本で失効させる。失効させた結合には新しい配送ジョブを入れない。server は対象に結び付いた配送 capability を載せた失効ジョブを DB キューへ入れ、runner が push-gateway へ伝える。runner は、初回も再送も配送を始めるたびに、配送対象の結合が server の正本で有効なままかを確かめ、失効済みの結合のジョブは配送せずに終了させる。push-gateway は配送 capability から installation を解決し、その installation の配送 capability 世代を進めて既存の配送 capability を無効にし、失効の tombstone を残す。世代の検査は最後の関門とし、失効の反映より前に配送を始めた分は APNs／FCM が受理した時点で取り消せない。失効を確かめられないジョブは静かに捨てず、運用アラートにする。復旧では [バックアップと復旧の運用要件](../operations/backup-recovery.md)の「復旧の条件」に従い、別に保全した失効の記録を配送の再開より先に再適用する。

### push-gateway が持つ状態

- push-gateway は、installation、プラットフォーム、暗号化した端末トークン、端末トークンの世代、配送 capability の世代、installation の会社の識別子、会社ごとのモバイル push の状態、失効の tombstone、登録証明の消費状態、配送 request の受理状態を、専用の authority store に保存する。authority store は、push-gateway が正本として使う保存領域とする。通知をいつ誰に送るかの判断、配送ジョブ、承認の状態は server の正本に残し、push-gateway へ写さない。
- 単一ホスト構成では同じ PostgreSQL サーバーに置いてよいが、server の正本とは論理データベースまたは schema とデータベース role を分ける。server・runner・連携 gateway には、この authority store への読み書き権限を与えない。
- 端末トークンは平文で保存しない。暗号化鍵は配送 capability の鍵と分け、どちらもボールトに保管する。authority store のバックアップには暗号化済みトークンと authority store のメタデータが残るため、バックアップはサービス用秘密情報と同じアクセス制御と保持方針で扱う。

### 通知に含めてよい情報

- APNs／FCM へ送る payload は、固定の起動通知または固定の data-only wake に限る。固定文言は「Pelway に確認事項があります」のような、業務の対象を特定しない文言とする。
- payload に、案件名、顧客名、チャンネル名、依頼本文、承認対象の本文、添付名、送信者名、金額、期限、判断の内容、個別画面への deep link、task や approval の識別子を入れない。
- request ID、期限、配送 capability のような配送制御の値は内部処理に使ってよいが、画面に見せる通知本文へ入れない。配送 capability は runner と push-gateway の間だけで使い、APNs／FCM へ送らない。request ID は task や approval の識別子を写さない、推測できない値にする。
- 通知を開いたときは、個別の業務画面へ直接飛ばさず、認証済みのモバイルアプリが「今日」または承認一覧を開く。業務内容はアプリが本体 API から認証済みの経路で取得する。APNs／FCM の payload を業務データの配送経路にしない。
- この境界は [ADR 0003](0003-audience-bound-agent-output.md) と同じ考え方に従う。ロック画面と push 提供元は、依頼されたチャンネルの読者ではないため、業務内容を載せない。

### 資格情報の保管と注入

- APNs の token 認証の署名鍵、FCM の service account または workload identity の設定、端末トークンの暗号化鍵、配送 capability の鍵、installation 登録証明の署名鍵は、利用者の連携アカウントの資格情報ではなく、Pelway 本体のサービス資格として扱う。保管は Pelway サービス運用側のボールトを正本とし、利用者またはテナントの連携ボールトとは分ける。server の DB、リポジトリ、コンテナイメージ、環境変数、設定ファイル、監査、ログ、メトリクス、AI Bot、モデル、task sandbox に置かない。
- 各資格は、それを使う 1 つのサービスプロセスにだけ注入し、ほかのプロセスへ転送しない。APNs の署名鍵、FCM の資格、端末トークンの暗号化鍵、配送 capability の鍵は push-gateway にだけ注入し、installation 登録証明の署名鍵は server にだけ注入する。push-gateway は登録証明の検証用の公開鍵だけを持ち、署名鍵は持たない。注入は起動時の読み取り専用の受け渡しまたはメモリへの注入とし、使うプロセスの外に複写しない。サービス資格専用のブローカーコンポーネントは置かない。根拠は「検討した案」を参照。
- push-gateway は APNs への接続に token 認証を使い、注入した署名鍵で署名した短期の JWT を携え、有効期限の間は提供元の更新制限に従って再利用し、配送ごとに作り直さない。証明書による接続方式は採らず、保管と注入の対象を署名鍵の 1 種類にそろえる。FCM では、workload identity federation を使える環境では長期の service account key を避け（[Google Cloud Workload Identity Federation](https://cloud.google.com/iam/docs/workload-identity-federation)）、push-gateway が Google の token 発行先（STS・OAuth 2.0・IAM Credentials）から短命の access token を取得する。token 発行先へ送るのは、資格の証明と、token 発行の手順が必須とする項目（audience、grant の種別、scope など）に限り、端末トークンや通知内容、業務データは送らない。この取得経路は [ADR 0012](0012-production-topology-single-host.md) の外向き通信の例外に含める。service account key を使う場合も同じ保管と注入の境界に従い、回転と失効の手順を運用で決める。
- この適用は [ADR 0017](0017-credential-broker-vault.md) の範囲を変えない。ADR 0017 は共有の作業環境で利用者の外部サービス資格を使う境界であり、ここで扱うのは Pelway 本体のサービス資格で、共有の実行環境には置かない。生の資格情報を共有の実行環境やログへ出さない保管原則は共通とする。
- 必要な資格情報、暗号化鍵、設定のどれかが欠けている構成では、push-gateway は配送を開始しない。資格情報の一部だけを見える状態で起動しない（[ADR 0015](0015-inspection-gate-fail-closed.md)）。

### 配送要求、再送、失効トークン

- runner から push-gateway への配送要求は、不透明な配送 capability、request ID、期限だけを持つ閉じた形式とする。server と runner が通知本文やプラットフォーム別の payload を指定する欄は作らない。
- push-gateway は、配送 capability、期限、失効世代、request の受理状態を検査してから配送する。検査を通らない要求は送らない。配送の開始は、世代が現行であることの検査と配送中への記録を authority store の同じ transaction で済ませたときに限り、network への送出はその transaction の外で行う。この世代の状態を、失効確定と配送開始の順序を決める権威ある状態とする。世代が進む前に開始した配送は完了し得るが、世代が進んだ後に始まる配送は拒否される。失効が server で確定してから世代が進むまでの間に始まった送出は取り消せず、これは非同期の中継に固有の窓とする。この窓を小さく保つため、runner は失効と状態の伝達のジョブを配送ジョブに優先して処理する。authority store の状態を確かめられないときは配送せず、運用アラートにする。
- APNs／FCM の応答は、push-gateway の内側で次の閉じた分類に変える。提供元の応答本文、端末トークン、資格情報は server へ返さない。

| 分類 | 意味と扱い |
|---|---|
| `accepted` | 提供元が受理した。端末へ届いたことや利用者が読んだことの証拠にはしない。 |
| `invalid_endpoint` | 提供元が端末トークンの失効を明示した。その世代の端末トークンを失効させ、以後の配送を止める。 |
| `retryable` | 提供元が一時的な障害または送信量制限を明示し、同じ request ID のまま再送してよい。延期指示は再送までの時間に正規化し、期限を超えて再送しない。 |
| `uncertain` | ネットワーク障害やタイムアウトで提供元の応答が分からない。重複の可能性を記録したうえで、期限の範囲内なら同じ request ID で再送してよい。 |
| `configuration_fault` | topic、環境、証明書、service account などの構成が疑われる。端末トークンを失効させず、運用アラートにする。 |
| `permanent_request_fault` | 要求そのものが不正で、再送しても通らない。 |

- `retryable` と `uncertain` の再送は、runner が DB キューで制御し、同じ request ID、同じ配送 capability、元の期限の範囲内に限る。再送の回数は [13 の X07](../technical/v0.7/body/13-operational-defaults.md) の運用初期値に従う。再送間隔は、APNs／FCM が返す延期指示と提供元の再送指針に従い、短い間隔での再送を繰り返さない。期限切れ後に自動で再送せず、新しい通知が必要なら server が新しい request として発行する（[APNs の応答処理](https://developer.apple.com/documentation/usernotifications/handling-notification-responses-from-apns)、[FCM のエラーコード](https://firebase.google.com/docs/cloud-messaging/error-codes)）。
- push-gateway は、request ID ごとの受理状態と配送試行の分類を authority store へ記録し、request ID を最初に受理した配送 capability と期限に結び付ける。同じ request ID が配送中に重なったときは 1 件だけを配送中にする。`accepted`、`invalid_endpoint`、`configuration_fault`、`permanent_request_fault` が確定した request ID は新たに配送せず、記録した分類を返す。`retryable` または `uncertain` で終わった試行の後に同じ request ID が来た場合は、期限と runner の再送回数の範囲で次の配送試行として扱う。配送中の状態で push-gateway が停止した request は、提供元の応答を確かめられないため `uncertain` として扱う。最初に結び付いた値と違う配送 capability または期限を載せた再送は配送せず、`permanent_request_fault` として扱う。`uncertain` の再送では固定の通知が重複し得る。これは [ADR 0016](0016-external-email-sending.md) の「応答が得られなかった送信は再送せず」と違う扱いだが、起動通知は業務操作も業務内容の開示も伴わないため、期限と回数を絞った重複を許す。
- 失効トークンの判定は、APNs の `Unregistered` または FCM の `UNREGISTERED` のように、提供元が恒久的な失効を明示した応答だけに限る。topic や環境の不一致は `configuration_fault` とし、端末トークンを失効させない（[APNs の応答処理](https://developer.apple.com/documentation/usernotifications/handling-notification-responses-from-apns)、[FCM のエラーコード](https://firebase.google.com/docs/cloud-messaging/error-codes)）。
- 端末トークンを失効させたときは、その端末トークン世代を tombstone として残し、その世代への配送を拒否する。失効した世代の端末トークンの暗号文は消し、tombstone には再使用できる端末トークンや配送 capability を残さない。installation 自体の失効では配送 capability の世代を進め、古い世代の配送 capability を拒否し、以後その installation の回転も受け付けず、現行の端末トークンの暗号文も消す。端末からの失効要求だけは変わらず受け付ける。tombstone は [13 の R16](../technical/v0.7/body/13-operational-defaults.md) の削除・失効・操作抑止/照合記録として、最小項目と期限に従う。モバイルアプリは次回起動時またはトークン更新時に、新しい端末トークンで回転または再登録する。監査行と tombstone は、利用者や installation を削除したときに連鎖して即時消去しない。

### 監査と観測の境界

- server の監査には、通知要求の種類、依頼または承認の参照、request ID、配送対象の installation 参照、runner 経由で返った閉じた分類を残す。通知 payload や端末トークンは残さない。
- push-gateway のログとメトリクスには、端末トークン、配送 capability、APNs／FCM の資格情報、提供元の応答本文、request ごとの自由な文字列を出さない。メトリクスの label は閉じた分類だけにする。
- APNs／FCM は国外で処理・保存される可能性のある外部サービスとして扱う。モバイル push は初期 off とし、権限のある利用者または管理者が有効化する。有効化前は server が登録証明と配送ジョブを発行せず、push-gateway は配送を開始しない。会社のモバイル push を停止するときは、停止の判断と同じ transaction で、登録証明の発行、配送 capability の結び付け、配送ジョブの投入を止め、利用者の除去と同じ手順でその会社のすべての結合を server の正本で失効させ、対象の配送 capability を載せた失効ジョブと、停止した会社の状態を伝えるジョブを DB キューへ入れる。結合の失効により、停止の時点でキューに残った配送ジョブは runner の事前の確認を通らない。停止が push-gateway に反映された後は、その会社の登録と回転は公開経路でも拒否され、停止前に発行した登録証明では installation を作れない。端末からの失効は変わらず受け付ける。端末トークンを残した休止の扱いは用意しない。再有効化したときは、端末が次回の起動で登録し直す。
- 設定画面には、固定の起動通知、端末トークン、配送制御の値が APNs／FCM に送られることを確認できる文言を出す。有効化と停止は監査に残す。有効にしても送るのは固定の起動通知、端末トークン、提供元の配送制御の値だけであり、配送 capability と国内完結の対象になる業務データは送らない。

## 検討した案

- **本体 API または連携 gateway に APNs／FCM 接続を持たせる（採らない）**: 構成は簡単だが、server が端末トークンとプラットフォームを知り、APNs／FCM の資格情報と監査境界が本体へ広がる。資格情報を分ける目的に反するため採らない。
- **Buzz の push-gateway 分離（採用の型）**: Buzz は `buzz-push-gateway` を APNs／FCM への最終配送だけを行う独立プロセスとし、relay に APNs／FCM の資格情報を持たせない。配送要求にはアプリの payload を持たせず、端末プラットフォームを gateway の内側に隠す（[Buzz push-gateway deployment](https://github.com/block/buzz/blob/main/docs/push-gateway-deployment.md)、[Buzz ADR: push gateway hides each installation's platform](https://github.com/block/buzz/blob/main/docs/adr/0004-push-gateway-hides-device-platform.md)）。この「業務側は不透明な配送 capability だけを持ち、最終配送は独立コンポーネントが持つ」型を採る。Nostr relay 固有の lease や workflow の仕組みは採らない。
- **ntfy のような汎用 pub-sub 通知サービスを使う（採らない）**: ntfy は HTTP で通知を出せる汎用の pub-sub サービスだが、topic への配送そのものは Pelway の承認状態と配送 capability を結び付けない。採用しても installation の登録、端末トークンの保管、失効と再送の処理は残るため、中継の正本にはしない。ntfy のホステッドサービスを使う形では、固定通知の通る外部経路も増える（[ntfy README](https://github.com/binwiederhier/ntfy)）。
- **プラットフォームごとの gateway を server から呼び分ける（採らない）**: 実装は単純だが、server が installation のプラットフォームを知る必要がある。Buzz と同じく、プラットフォームは push-gateway の内側に隠す方を選ぶ。
- **installation の登録と回転を server 経由にする（採らない）**: server が端末トークンとプラットフォームを平文で知るか、push-gateway 向けの暗号化した envelope を server のキューに置く必要がある。前者は保管境界に反し、後者は server が配送に関わらないデータの一時保管と失敗処理を持つ。登録に必要な経路だけを公開し、端末トークンは最初から push-gateway へ直接送る方を選ぶ。
- **サービス資格専用の資格情報ブローカーを置き、署名と token 取得を仲介させる（採らない）**: APNs の JWT 署名、FCM の access token 取得、登録証明の署名を専用のブローカーコンポーネントに集める案。push-gateway は配送ごとに端末トークンの復号と配送 capability の検証を行うため、暗号化鍵と配送 capability の鍵という長期の鍵をどのみち持つ。ブローカーを足しても増える守りは限られる。登録証明の署名を server の要求ごとに仲介させる形では、server を制御した攻撃者が同じ要求を送れるため、server の侵害への抑止にもならない。コンポーネントと通信経路を増やす代償に見合わないため採らない。利用者資格を扱う [ADR 0017](0017-credential-broker-vault.md) のブローカーとは対象が違い、この決定は ADR 0017 の範囲に触れない。

## Consequences

- push-gateway とモバイルアプリの実装は別 Issue で行う。この ADR は実装を済ませたことにしない。
- モバイル push を有効にする構成では、[ADR 0012](0012-production-topology-single-host.md) の外向き通信の例外に、push-gateway から APNs／FCM への固定の起動通知と端末トークンの送信と、FCM の短命の access token を取得する Google の token 発行先への接続を加える。
- モバイル端末から本体 API や push-gateway への接続をそもそも許すか、管理外の端末をどう扱うかは v0.7 の未決事項（08・10）のままとする。この ADR は接続を許可する決定ではなく、構成図の線は接続の可否を示さない。
- APNs／FCM または push-gateway が使えないときは、モバイル push だけが止まる。承認の状態本体は server に残り、モバイルアプリを開けば確認できる。
