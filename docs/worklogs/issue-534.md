# Issue #534 の作業ログ

## 結果（台本モード、クラウドの Linux、2026-12-28）

| 測ったもの | 外向き | loopback | 終了コード |
|---|---|---|---|
| `demo_script_runs_over_http_from_request_to_handover`（HTTP で台本を通す試験） | 0 件 | 21 件 | 0 |
| `client/scripts/dev.ts`（cargo、サーバー、electron-vite、Electron の全子プロセス）で台本を画面で通し、20 秒置いて窓を閉じる | 0 件 | 136 件 | 0 |

2 行目では `PELWAY_LLM_MODE=script` と目印のキーを渡し、起動中の全出力にキーが 0 件、メール本文の一部が 0 件だった。

## 条件ごとの確かめ方

- 外向きの接続: 上の表。Issue の案は全拒否のネットワークで試行を数えるものだったが、`strace` は成否によらず試行を数えるので、ネットワークは変えていない。
- 「メール API につなぐコードが無い」: 今は `pelway-mail` があり、文字どおりには成り立たない。`PELWAY_MAIL_SEND_ENABLED` が無ければ送信の部品を作らない（`crates/pelway-http/src/mail.rs` の `Mailer::from_vars`）ことと、上の実測に置き換えた。
- 疑似送信の記録に宛先と確定した本文が残る: `demo_script_runs_over_http_from_request_to_handover` が `sent[0].payload` を見ている。
- 本文がログに出ない: `crates/pelway-http/src/no_body_logs.rs`。キーは上の実測で確かめた。

## 決めたこと

- プロキシの環境変数を外してから測る。クラウドの環境は loopback の中継を通すので、付けたままだと外への通信が loopback に見える。
- 測る前に、文書用のアドレスへの UDP の `connect` を 1 回数えられるか確かめる。`strace` が使えない環境で「0 件」と出るのを防ぐ。
- `strace` に `abbrev=none` を付ける。`-s 0` だけだと `sendmmsg` の宛先が省かれ、数え漏らす（レビューで見つかった）。上の表は、付けた後に測り直した値である。
- 名前解決は、宛先が loopback でも外向きに数える。

## 未検証

- Windows の実機。手順の PowerShell は動かしていない。
- LLM（z.ai）につないだときの接続先。リハーサルで記録する。
- IPv6 のある Linux と WSL。測った環境に IPv6 は無い。Chromium が IPv6 の到達性を調べる UDP の `connect` が、外向きに数えられるおそれがある。この `connect` はパケットを送らない。
- 起動から 20 秒より後に Chromium が始める通信。
