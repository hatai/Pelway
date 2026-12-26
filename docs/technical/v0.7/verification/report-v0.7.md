# v0.7 点検記録

対象は文書。両会議の担当限定確認、相談指摘の採否、最小補正を反映した。runtime試験・適法性・人員受諾・実I/O許可の確認ではない。

## 静的点検

検査時刻は2026-11-09T01:50:20.038594+09:00（JST）。元文書183件のhash不変、欠落0。履歴コピー182件一致。凍結v0.6 ZIPのSHA256は `d00c771272000d529197b7dca16d1d16fe56b07e82c0d0e4b315da8e4e7c3927` で指定値と一致した。

現行版20 Markdownファイルの相対参照416箇所を検査し、欠落ファイル/アンカー0。元100見出しと現行130見出しを160行の対応表へ収録し、未対応0、本文アンカー重複0。旧表示キー/文言の限定回帰検査はエラー0。

詳細は[静的点検](static-checks.json)、[相対参照一覧](relative-links.json)、[原本hash台帳](source-preservation.json)、[節対応JSON](section-correspondence.json)。過去資料sources内の旧相互参照・絶対パスまで他環境で動くという保証ではない。Web出典の再調査は当係では行わず、市場担当の既存根拠照合と到達状況の記録を区別して保持した。

## 意味・確認範囲

取消Pは要件の明示的変更として旧保証を置換。資格発行から5秒以内の内部開始受理、開始受理と物理送出の区別、根拠失効の別検査、結果不明の無断再実行禁止、内部目標と対外保証の分離を照合した。九状態を増やさず、停止証拠なしにstoppedへ移さない。X03〜06の送信結果不明とU07の外部run停止確認を分離した。

UIの除外表示は出力先の権限で分け、停止要求の表示は実際の発行証拠がある場合だけ使う。外部run専用reason-stop-confirmingは最新の撤回判断に従い維持。U07は相手APIの存在未確認、読取のみ、自動再取消/再送なし、API不存在時の推奨経路を未決として追記した。

市場/法務/財務/営業の限定最終確認で追加の必須修正なし。製品/技術/UIの確認時の指摘は補正し回帰点検した。Codex2件/Claude4件は固定相談稿の指摘として反映し、その後の表示補正まで再相談したとはしない。[採否](../reviews/disposition-v0.7.md)で追跡する。

## 梱包検査

最終ZIPの全ファイルを開きCRCを検査し、展開内容のSHA256を元の納品フォルダ各ファイルと照合する。ZIP自身のhashと最終梱包結果は自己参照を避け、外部のpelway-technical-docs-v0.7.zip.verify.json及び.zip.sha256に記録する。納品時はこれらの検査が通ったZIPだけを渡す。

## 未実施・限定

実装、D1〜12/S01〜20/V01〜09等のruntime試験、障害注入、復元演習、性能/原価実測、法的当てはめ、実在担当と不在経路の確保は未完。Mermaidは手順の意味のみ確認し全rendererでの描画検証ではない。実接続・実外部I/O・支出・Git・PC設定変更は行っていない。U01〜07を残し、文書完成を実運用可能と読み替えない。

## チーム運用4点の試験導入（2026-11-09 JST）

管理情報は[status.md](../status.md)へ集約し、W01/W02に担当・成果物・完成条件/方法・仮置き期限を記録。6状態と停滞時の理由/次の一手/担当、濱田さんの判断窓口と推奨/影響/承認範囲を追加した。U01〜07の技術上の正本は08のまま、本文は変更しない。未決全部を承認待ちへ変更していない。製品仕様、決定値、実I/O無効を維持し（Grok Bot報告：文書完成見張りは納品後終了、当係で状態未照合。既存の保留作業は再開しない）、追加の会議・全員返信・ツール導入を行わない。

技術・製品の01:48 JST回答が条件に挙げた旧稿01:43 JSTの2点は、01:47 JST納品版で既に補正済み。U07にAPI未確認/不存在条件、03にafter-startの新日英文言があり、最新の限定回帰検査で照合する。

本文README及び01〜13の14ファイルは01:47 JST納品ZIPと内容hashが一致。集合hash（相対パス、NUL、SHA256、改行をファイル名順に連結したUTF-8のSHA256）は `992c774afcc646058947e116cbbeadb3067351a779c9c6103cedcce1dcf477a9`。変更は管理記録とその機械点検出力に限定。旧納品ZIPは /workspace/pelway-technical-docs-v0.7-before-team-ops-20261109-0147.zip に保全し、旧hashは95971c4fc92209c90a5e798c9550ed2d8cf3a5cedc62f7a6c5144eec02585aac。

本文統合の第三者限定確認は既存7担当の記録を再利用。今回追記した運用記録自体は自己点検のみであり、W02はGrok Botの限定確認を依頼する検証待ちとした（当時。その後、条件付き確認を受領・充足し完了。末尾節参照）。未受領の確認を取得済みと扱わない。これは本文を未完成へ戻すものでも、AIを人間の独立審査者とするものでもない。

### W02 条件付き確認の反映と自己点検（2026-11-09 01:5x JST）

- 受領：Grok Botはstatus.mdと本reportの内容に限定して確認（ZIP未独立検証）。条件①見張り記述の帰属付き訂正、②W02合否の具体化を反映。担当限定確認として、UI（03/06の2件と用途分離）・技術（U07の照会API未確認/不存在時は24時間で人へ、自動再取消・再送なし）が01:51 JSTに再照合OKと報告（受領のみ記録）。
- 実測（事業企画係の自己点検）：verify.py再実行 static_pass=true、相対リンク416件エラー0、重複アンカー0、原本183件 変更0/欠落0、凍結v0.6 ZIP SHA一致。本文14ファイルは01:47旧ZIPと差分0。納品ZIP SHA-256 05f81416…89c9・1,247,050 bytes不変、229エントリ、CRC不良0、`.zip.verify.json`全229 file_sha256不一致0。
- 履歴182コピー：既存verify.py（26〜30行）で照合、archive_copies_verified=182・archive_copy_errors=0。前回記載の「対象外・未検証」は読取誤りのため訂正。
- 判定：2条件反映と自己点検がそろい、条件付き確認を充足。W02完了。新たな無条件第三者レビューは取得しておらず、更新ZIPのGrok Bot独立照合は未受領。ZIP検査は作成側の読取再検査。
- 差分範囲：今回の補正はstatus.mdと本reportのみで、ZIPへは未梱包。ZIP一致は梱包時manifestとの一致であり、現在のworkspace全体との一致ではない。

## 表示名の文字規則の追記（2026-11-19 JST）

Issue #489 に基づき body/06-i18n.md へ ch06-display-name（表示名の文字規則）を新設した。body/03-ai-bot-runtime.md には正本への参照を、body/08-decisions-open.md には未決 U08（バッジ紛らわしい語の拒否範囲）を登録した。節対応（current-sections.json・section-correspondence.json・source-correspondence.md）へ新節を登録し、対応は160行から161行へ、現行見出しは130から131へ増えた。
verify.py を再実行し static_pass=true（相対リンク440件エラー0、本文アンカー重複0、履歴コピー182件一致、元見出し・現行見出しの未対応0）。原本と凍結ZIPはこの環境に無いため not-run と記録された。
追記は文書のみで、runtime 試験・実装・実外部I/Oの許可を意味しない。紛らわしい語の拒否範囲は U08 として未決のまま。

## 監査事象への承認回答と主体削除後の保持（2026-11-19 JST、Issue #490）

03の監査節（ch03-s08）に、承認・却下・失効・取り下げの回答の監査事象への必須記録、監査行と`action_snapshot`/`approval_decision`の主体への外部キー依存の禁止（Botを外す・削除の操作での連鎖消去なし）、監査ログの仮名識別子（pseudonymous id）とhashへの限定（承認カードの本文を残さない。濱田さん決定 2026-11-19 17:23 JST）、同一transaction内の監査行の順序付け（単調な順序番号）、削除された主体を表す契約の`pelway-contract`配置を追記した。

実測（自己点検）：検証時刻 2026-11-19T17:34:54 JST、verify.py再実行 static_pass=true、相対リンク436件エラー0、節対応の未対応0、本文アンカー重複0、UI限定回帰エラー0。追記は03の既存節内で、見出しと対応表（section-correspondence）の変更なし。13のR11（記録から365日・本文を複写しない）・D01〜05と、#415の「残すもの」（監査ログは追記だけ、外す操作も監査に残す）との整合は目視で確認した。監査表の実装・移行、監査の外部搬出（#204）、署名付きチェックポイント（ADR 0007）は対象外のまま。

round 2（レビュー指摘への対応）: 監査行の保存項目を「節冒頭の定義（actor、承認snapshot、policy版、操作、結果、時刻、correlation ID）＋事象の種類」の一つの出力へ統合し、actor・承認者・依頼者は仮名識別子（pseudonymous id）、承認snapshotは版と内容hash、操作はlogical operation IDで保存する形を明示した。verify.py再実行 static_pass=true、相対リンク436件エラー0、アンカー重複0（検証時刻 2026-11-19T19:52:58 JST）。

round 3（レビュー指摘への対応・2026-11-21）: 監査行の保存項目の正本を04の`audit_events`の定義（actor、subject、操作、結果、snapshot hash、policy版、日時、prev_hash）とADR 0007の輸出項目（workspace_id、event ID、`hash`・`prev_hash`）へ明示的に参照させ、節冒頭のcorrelation IDと事象の種類（承認・却下・失効・取り下げの回答）をこの節の追加とした。既存項目への適用として、主体の識別子（actor・subject・承認者・依頼者）を仮名識別子（pseudonymous id）で保存し、承認snapshotは版と内容hashで、操作はlogical operation IDで参照させ、承認カードの本文・添付の中身は監査行へ複写しない（R11とADR 0007の記録しない項目の境界のまま）。verify.py再実行 static_pass=true、相対リンク442件エラー0（04・ADR 0007への参照を追加）、アンカー重複0（検証時刻 2026-11-21T11:16:46 JST）。

round 4（レビュー指摘への対応・2026-11-21・濱田さん決定 14:34 JST）: 送信承認待ちへの回答（snapshot版・承認decision版を参照）と判断待ちのまま確定した場合（decision_idと確定後の版を参照し、送信承認のsnapshot版を参照させない）の参照を書き分け、承認期限の到来など人・Botが回答しない期限切れの失効を、失効を確定したserverを記録主体として監査に残し応答の無い承認者・決定者へ帰属させない文を定めた。テストの固定文言にdecision_idと確定後の版・serverを記録主体の2行を追加。verify.py再実行 static_pass=true（検証時刻 2026-11-21T15:15:13 JST）。main e109a2b1をgit mergeで取り込み（mergeコミット bc903426）。

round 5（Claude 例外レビューの指摘への対応・2026-11-21）: 期限切れの失効の事象に、actorを失効を確定したserverとし、失効した承認のsnapshot版・承認decision版を結び付ける参照を明記した。送信承認待ちへの回答者必須の記述を承認・却下・取り下げに限定して期限切れ失効を外し、判断待ちに期限切れが無いため当該文の「決定者」を削った。テストの固定文言に失効した承認への参照の1行を追加し、serverの文言を行の修正に合わせて更新した。verify.py再実行 static_pass=true（検証時刻 2026-11-21T15:34:17 JST）。

## 送信先・taint・起点・Webhookの秘密の追記（2026-12-26 JST、Issue #182）

03へ ch03-outbound-destination（送信先の同一性と新規の宛先）、ch03-taint（taintと格上げ）、ch03-run-origin（実行の起点ごとの道具と入力）を、11へ ch11-webhook-secret（Webhookの秘密）を新設した。08へ未決 U09（送信先と起点の運用値）を登録した。節対応（current-sections.json・section-correspondence.json・source-correspondence.md）へ4節を登録し、対応は161行から165行へ、現行見出しは131から135へ増えた。current-sections.json の03・08・11の行番号は現在の本文に合わせ直した。

取り込み先は、次版の技術仕様が無いため v0.7 本文とした。ADR 0004・0009・0015・0016・0017 と技術文書 §3・§4 の関連節を grep と目視で照合した。verify.py を再実行し static_pass=true（節対応の未対応0、相対リンクのエラー0、本文アンカー重複0、履歴コピー182件一致）。原本と凍結ZIPはこの環境に無いため not-run。追記は文書のみで、起動方法の採用、実装、実外部I/Oの許可を意味しない。

レビューの指摘への対応: 段階が決まっていない操作を承認へ回さず止める行を分け、印の引き継ぎ先に後のrunのふるまいを変える設定を加えた。審査へ渡せる本文をPelwayが組み立てたものに限り、Webhookの秘密の発行と受信の開始を別の条件にし、署名の無い受信を不採用（採否は U09）とした。verify.py を再実行し static_pass=true。

## テナントの解決の追記（2026-12-26 JST、Issue #207）

04へ ch04-tenant-resolution（テナントの解決）を新設した。節対応（current-sections.json・section-correspondence.json・source-correspondence.md）へ1節を登録し、対応は165行から166行へ、現行見出しは135から136へ増えた。current-sections.json の04の行番号は現在の本文に合わせ直した。

内容は Issue #207 のコメントで hatai が確定した R1・R2 の8問に従う。ADR 0005・0012・0014 と、`pelway-http`・`pelway-auth`・`pelway-db` の今の実装を目視で照合した。verify.py を再実行し static_pass=true。原本と凍結ZIPはこの環境に無いため not-run。追記は文書のみで、認証基盤の実装、公開、実外部I/Oの許可を意味しない。

## sandbox controller・分離単位・提供元の条件の追記（2026-12-26 JST、Issue #184）

03へ ch03-sandbox-controller（sandbox controllerの分離）、ch03-sandbox-isolation（実行環境の分離単位とnetwork）、ch03-sandbox-provider（実行環境の提供元の条件）を新設し、08へ未決 U10（実行環境の提供元）を登録した。01・05には03への参照を足した。節対応（current-sections.json・section-correspondence.json・source-correspondence.md）へ3節を登録し、対応は166行から169行へ、現行見出しは136から139へ増えた。current-sections.json の行番号は、変更した章の現在の本文に合わせ直した。

ADR 0001・0003・0008・0012、技術文書 §4・§9.9、01・05・10 と、`scripts/egress-host-default-deny` の今の検査を目視で照合した。verify.py を再実行し static_pass=true。原本と凍結ZIPはこの環境に無いため not-run。追記は文書のみで、controller の実装、提供元の選定、実外部I/Oの許可を意味しない。

レビューの指摘への対応: controller が sandbox 側の network に接続する条件と着信の拒否を明記し、「隔離と秘密」の volume の文を、controller が要求の識別子から作る形にそろえた。verify.py を再実行し static_pass=true。
