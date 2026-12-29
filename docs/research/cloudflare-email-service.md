# Cloudflare Email Service の送信の調査（デモのメール送信）

[#1429](https://github.com/hatai/Pelway/issues/1429)（デモで、承認したメールを本物で 1 回だけ送る）の送り先として、Cloudflare Email Service の送信（Email Sending）の仕様を公式文書で確かめた記録。送り先に Cloudflare を選んだのは hatai。

- 確認日は 2026-12-25。根拠は `developers.cloudflare.com` の公式文書（Email Service と API リファレンス）で、操作の ID と `message_id` の見え方だけは、[#1440](https://github.com/hatai/Pelway/issues/1440) で実際に 1 通送って確かめた。ほかの応答と設定は実測していない。
- 「記載が無い」は、確かめた文書に見つからなかったという意味で、機能が無いという意味ではない。
- この文書は、実接続や実送信の許可ではない。

## 結論

- Pelway のサーバーから REST API で送れる。Workers のコードは要らない。
- 無料プランは、受信者が確認の操作を済ませた宛先にしか送れない。デモのテスト宛先だけに送る条件を、Pelway の許可リストと Cloudflare の 2 か所で守れる。
- 二重送信を防ぐ冪等キーの記載は無い。**応答が得られなかった送信は再送せず、結果不明として人の確認へ回す。**
- 送信の記録は API で引けるが、Pelway の操作と 1 対 1 に結び付く項目が無い。照合の材料にはなるが、「未送信」の証拠には使わない。

## 送信の API

| 項目 | 内容 |
|---|---|
| 状態 | [ベータ版](https://developers.cloudflare.com/email-service/) |
| 要求 | [`POST /accounts/{account_id}/email/sending/send`](https://developers.cloudflare.com/email-service/api/send-emails/rest-api/)。API トークンを `Authorization: Bearer` で渡す |
| 成功の応答 | HTTP 200。`message_id` と、宛先ごとの `delivered`・`queued`・`permanent_bounces`・`suppressed_recipients` |
| 200 の意味 | [受理だけ](https://developers.cloudflare.com/email-service/api/send-emails/rest-api/#response)。相手への到達は保証しない。受理した後に迷惑メールの判定で止まることもある |
| Message-ID | [Cloudflare が付ける](https://developers.cloudflare.com/email-service/reference/headers/)。自分で指定した値は使えない |
| 独自のヘッダー | [`X-` で始まる名前](https://developers.cloudflare.com/email-service/reference/headers/#custom-x-headers)なら付けられる |
| 冪等キー | 記載が無い |
| 件名と大きさ | [件名は 998 文字、全体は 25 MiB まで](https://developers.cloudflare.com/email-service/platform/limits/#email-content-limits) |

## 失敗の分け方

[エラーの一覧](https://developers.cloudflare.com/email-service/api/send-emails/rest-api/#error-responses)をもとにした、Pelway 側の扱いの案。

| 応答 | 扱い | 根拠 |
|---|---|---|
| 200 で宛先が `delivered` か `queued` にある | 送信済み | 受理された。`queued` の後で配送に失敗することがある |
| 200 で宛先が `permanent_bounces` か `suppressed_recipients` にある | 届かなかった | 宛先ごとの結果が明示されている。`suppressed_recipients` は下の設定が有効なときだけ返る |
| 200 だが本文を読めない、宛先がどの一覧にも無い | 結果不明 | 受理された可能性がある |
| 400・401・403・404・409・429 で、本文が一覧にあるエラー | 送られていない | 400・409・429 は「送らない」と明記されている。401・403・404 は拒否の説明からの推定 |
| 上の番号で、本文が一覧のエラーではない | 結果不明 | 途中の中継が返した応答と区別できない |
| 500・503 などの 5xx | 結果不明 | 500 と 503 は「送らない」と明記されているが、二重送信を避けるため安全側に置く。ほかの 5xx は記載が無い |
| 接続を確立する前の失敗 | 送られていない | 要求が出ていない |
| 接続した後の切断、時間切れ | 結果不明 | 要求が届いた可能性がある |

- 「送らない」の明記は、[送信 API のリファレンス](https://developers.cloudflare.com/api/resources/email_sending/methods/send/)の番号ごとの説明にある。
- 配信を止められている宛先は、[Drop suppressed recipients](https://developers.cloudflare.com/email-service/configuration/domains/#drop-suppressed-recipients) が無効（既定）なら 400 のエラーになり、有効なら `suppressed_recipients` に入る。有効でも、すべての宛先が止められていれば 400 になる（[エラーの一覧](https://developers.cloudflare.com/email-service/api/send-emails/rest-api/#error-responses)のコード 10205）。宛先が 1 件の送信では、どちらでも 400 になる。

## 結果不明の照合

- [GraphQL の `emailSendingAdaptive`](https://developers.cloudflare.com/email-service/observability/metrics-analytics/) で、1 通ごとの記録を引ける。項目は日時、状態、`from`、`to`、`subject`、`messageId` など。保持は 31 日。トークンには Analytics Read の権限が要る。
- 独自のヘッダーは、この記録の項目に無い。応答を失うと `message_id` も分からないため、自動の照合は宛先・件名・日時の一致までになる。同じ宛先へ同じ件名で送ると区別できない。
- 記録が現れるまでの時間と、全件が必ず残るかは記載を見つけられなかった。記録が無いことを「未送信」の証拠にしない。
- 管理画面の [Activity log](https://developers.cloudflare.com/email-service/observability/logs/#message-preview) では、送ったメールのヘッダーを見られる。`X-Pelway-Operation-Id` のような操作の ID を付けて送れば、人が確実に照合できる。保持は約 7 日。実際に 1 通送り、ID が管理画面のヘッダー表示と届いたメールの両方にそのまま出ることを確かめた（[#1440](https://github.com/hatai/Pelway/issues/1440)）。
- 同じ送信で、API が返した `message_id` は、届いたメールの `Message-ID` と一致した。
- 受理した後の配送の結果は、[Event subscriptions](https://developers.cloudflare.com/email-service/reference/event-subscriptions/) でも受け取れる。受け取りには Cloudflare Queues が要る。
- Activity log のヘッダーの表示は Email preview の設定が有効なときだけ使え、[新しいドメインでは最初から有効](https://developers.cloudflare.com/email-service/configuration/domains/#email-preview)。有効な間は、本文が約 7 日 Cloudflare に残る。

## 宛先の制限と料金

- [無料プランは、アカウントに登録して確認の済んだ宛先だけ](https://developers.cloudflare.com/email-service/platform/limits/#verified-destination-addresses)。それ以外の宛先は 403（コード 10208）で拒否される。任意の宛先へ送るには Workers の有料プランが要る。
- [確認の済んだ宛先への送信は、どのプランでも無料](https://developers.cloudflare.com/email-service/configuration/destination-addresses/)。確認は、受信者が届いたメールのリンクを開いて行う。
- 有料プランでは、この制限が外れる。Pelway の許可リストはプランに関係なく要る。
- 有料プランは[月 3,000 通まで込み、超えた分は 1,000 通ごとに 0.35 ドル](https://developers.cloudflare.com/email-service/platform/pricing/)。

## ドメインの準備で気を付けること

- 送信元は、Cloudflare のアカウントにあるドメインから選ぶ。[サブドメインを単独の送信ドメインにできる](https://developers.cloudflare.com/email-service/configuration/subdomains/#add-a-subdomain-to-email-sending)。
- DMARC のレコードが無いドメインを登録すると、[`p=reject` のレコードが自動で足される](https://developers.cloudflare.com/email-service/configuration/domains/#sending-records)。同じドメインでほかのサービスからもメールを送っていると、そのメールが拒否されることがある。
- 普段のメールに使うドメインを避け、送信専用のサブドメインを使う。ただし、サブドメインに DMARC が無ければ、そこにも `p=reject` が足される。

## 確かめられていないこと

- メールの本文と記録を、どの国で処理・保存するか。Email Service の文書では見つけられなかった。
- 送信の記録が現れるまでの時間。
- API トークンの権限を、特定のドメインの送信だけに絞れるか。
