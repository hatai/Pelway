# Issue #1117 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: feature map がコードの実際とずれ、まだ無い経路（利用者の操作からの承認カード生成、クライアント画面からの操作、監査チェックポイントのサーバー統合）を「動く」と書いてしまう。
  確かめ方: 各ファイルの `Driving it with verify-run` で、verify-run が駆動する経路と駆動しない経路を分けて書き、crate のテスト・HTTP テストの実行コマンドを併記する。PR 本文で該当箇所を引用して確認する。
- 失敗の筋: 5 領域のファイルが 4 問の見出し（`Sub-features` / `How to get to it (user POV)` / `Driving it with verify-run` / `Gotchas`）のどれかを欠き、利用者の道筋と駆動の区別がつかない。
  確かめ方: 5 ファイルそれぞれに 4 つの見出しがあることを目視で確認し、PR 本文に確認したことを書く。
- 失敗の筋: README が既存の機能表の焼き直しになり、規約・前提条件・証拠と skip の報告規則・sweep の順序のどれかが抜ける。または、証拠と skip の規則を `references/` の正本と二重定義して食い違う。
  確かめ方: README に 4 つの要素がそれぞれ書かれていることを確認する。証拠と skip は `references/` の正本への参照と運用に必要な最小の要点に留め、判定規則そのものは複写しないことを読んで確認する。
- 失敗の筋: implement-issue への組み込みが、読み飛ばされる位置や曖昧な条件（「振る舞い」の範囲が分からない）になり、守られない規則になる。
  確かめ方: 組み込んだ箇所で、いつ（どの round で）・何を（どの領域の振る舞いの変更に）・どう確かめるかが具体的に書かれていることを、PR 本文で引用して確認する。
- 失敗の筋: 週次ループへの相乗りが README の宣言だけで、週次の棚卸しの手順（`docs/agents/command-team-details.md`）に載らず、実際には回らない。または逆に、正本の手順だけに書いて README から辿れず、map を保守する側が気づかない。
  確かめ方: `docs/agents/command-team-details.md` の週次の棚卸しの節に feature map の棚卸しの手順があり、README からその節への参照があることを確認する。
- 失敗の筋: `channel-messages.md` を核の領域の map として広げるとき、既存の verify-run の段や証拠ファイルへの言及を壊し、README の表の「動く」という状態と矛盾する。
  確かめ方: 既存の段番号と証拠ファイル名の言及を残したまま、核の領域として不足する契約（メッセージの形・`member_kind`・スレッド）だけを足す。`mise run verify` で退行が無いことを確かめる。
- 失敗の筋: 棚卸しの手順が、週次の棚卸し担当の権限（正本を編集しない、成果は報告ファイルに書く）と矛盾し、map を直接直させる形になる。
  確かめ方: 棚卸しの手順が、ずれの検出と報告ファイルへの記録までに留まり、map の修正は振る舞いを変える PR または別 Issue に委ねる形になっていることを確認する。

実装前の不在確認（2026-12-11、`agent/1117-feature-map-core`、base `ccb7a2cbc`）:

- `.agents/skills/verify-pelway/features/` に承認フロー・タスク状態遷移・AI Bot 表示と引き継ぎ・監査チェックポイントのファイルは無い（既存は `channel-messages.md`・`mention-proposal.md`・`decision.md`・`mail-draft.md`・`client-ui.md` の 5 件）。
- `features/README.md` に規約・前提条件・証拠と skip の報告規則・sweep の順序の記述は無い（機能の表と 4 見出しの決まりだけ）。
- `.agents/skills/implement-issue/SKILL.md` に feature map の記述は無い。
- `docs/agents/command-team-details.md` に feature map の記述は無い。

受け入れ条件はすべて文書確認型（skill `implement-issue` の詳細文書「確かめ方が確認の手順の条件」に当たる）のため、red テストは書かず、実装後に PR 本文で該当箇所を引用して確認する。

## 失敗の筋（最終）

- 失敗の筋: feature map がコードの実際とずれ、まだ無い経路（利用者の操作からの承認カード生成、クライアント画面からの操作、監査チェックポイントのサーバー統合）を「動く」と書いてしまう。
  確かめ方: 各ファイルの `Driving it with verify-run` で verify-run が駆動する経路と駆動しない経路を分け、crate のテストの実行コマンドを併記していることを読む。`How to get to it (user POV)` で利用者の道筋が通っていない領域は通っていないと明記していることを読む。
- 失敗の筋: 5 領域のファイルが 4 問の見出し（`Sub-features` / `How to get to it (user POV)` / `Driving it with verify-run` / `Gotchas`）のどれかを欠く。
  確かめ方: 5 ファイル（`approval-flow.md`・`task-state.md`・`channel-messages.md`・`ai-bot-handoff.md`・`audit-checkpoint.md`）それぞれに 4 つの見出しがあることを目視で確認する。
- 失敗の筋: README が規約・前提条件・証拠と skip の報告規則・sweep の順序のどれかを欠く。または証拠と skip の規則を `references/` の正本と二重定義して食い違う。
  確かめ方: README に 4 つの節があることを確認する。証拠と skip は正本への参照と要点に留め、判定規則の複写が無いことを読む。
- 失敗の筋: implement-issue への組み込みが、いつ・何を・どう確かめるかの曖昧な規則になり、守られない。
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の手順 4 に、対象となる差分・読むべき map・確かめる時点（コミットの前）が具体的に書かれていることを読む。
- 失敗の筋: 週次ループへの相乗りが README の宣言だけで、週次の棚卸しの手順に載らず実際には回らない。
  確かめ方: `docs/agents/command-team-details.md` に「feature map の棚卸し」の節と棚卸し Issue のテンプレートの受け入れ条件があり、README から週次の節への参照があることを読む。
- 失敗の筋: `channel-messages.md` を核の領域の map として広げるとき、既存の verify-run の段や証拠ファイルへの言及を壊す。
  確かめ方: 段番号（起動の合図・段 2・3・5・9）と証拠ファイル名の言及が残っていることを読む。`mise run verify` で退行が無いことを確かめる。
- 失敗の筋: 棚卸しの手順が棚卸し担当の権限（正本を編集しない、対象の PR にコメントしない）と矛盾し、map を直接直させる形になる。
  確かめ方: 「feature map の棚卸し」の節で、ずれの修正は棚卸し担当も指揮役も行わず改善ループの候補または別 Issue で扱うと書かれていることを読む。
- 失敗の筋: `mail-draft.md` の既存のずれ（main にある下書き生成を「無い」とする記述）を直すときに、verify-run の段 10 の実際の判定と食い違う直し方をする。
  確かめ方: `verify-run` の段 10（案A を含む投稿があっても読み直す経路が無ければ FAIL）と `mail-draft.md` の記述が一致していることを読む。
- 失敗の筋: 核の 5 領域と既存のデモの流れのファイルで同じ振る舞いを二重に書き、片方だけが古くなる。
  確かめ方: 重なる内容（A/B 案の提示・判断待ち・下書き）は新しいファイルから既存ファイルへの参照に留め、手順や段の細部を複写していないことを読む。

外した筋: なし。

## 実装者メモ（round 1）

対象 head: 16e28f959025ae4e7311be6f5f989d0092135274

1. 詰まった箇所: 手順 4: 受け入れ条件がすべて文書確認型で red テストを書けないため、詳細文書どおり実装前の不在確認と PR 本文への引用に置き換えた。既存の `features/mail-draft.md` が「main に決定後のメール下書き生成が無い」と main のコード（`crates/pelway-runner/src/lib.rs` の `complete_draft` が下書きを投稿して `AwaitingSendApproval` に進める）に矛盾していることを見つけ、初版の map として矛盾を残せないため同じ PR で実態に合わせた。verify のログ置き場に gitignore されていない `.scratch-1117/` を選び hk-check の trailing_whitespace に引っかかったため、gitignore 済みの `.pelway-verify/` の下に変えた。またこの実行環境では `/tmp` と `/home` が nobody 所有に再マップされていて verify-run のディレクトリチェーン検査のテストが決定論的に失敗するため、先例（`docs/worklogs/2026-12-03-trunk-nextest-upload.md`）どおり `TMPDIR=/dev/shm`（所有者が自分）を付けて `mise run verify` を実行した。検査ロジック自体は変えていない。
2. 曖昧だった文: 「保守規則「振る舞いを変える PR は feature map も同じ PR で更新する」が implement-issue の受け入れ条件に組み込まれる。」（Issue #1117「受け入れ条件」）
3. 仮定と解釈: 「implement-issue の受け入れ条件に組み込む」を、手順 4 で受け入れ条件を処理する段に、map に載る領域の振る舞いの変更なら map の更新が同じ PR の受け入れ条件に含まれると書く形と解釈した。review-pr 側への組み込みは受け入れ条件に無いため見送り、週次の棚卸しを安全網にした。「§8 の週次ループ」は親 spec（Issue #1110）が §8 と呼ぶ自己改善ループの週次処理（棚卸し担当の週次の棚卸し）と解釈し、`docs/agents/command-team-details.md` の週次の節と棚卸し Issue のテンプレートに組み込んだ。選ばなかった解釈: README だけに宣言を書く形（手順書に載らず実際には回らないため）。
4. 足りなかった情報・検証手段: poteto/verification-skill-example の feature map の実物（ファイル分割の粒度の例）は調査記録 `docs/research/verify-pelway-driving.md` の要約だけで、原本の個別ファイルは読んでいない。粒度は Issue の未決事項どおり初版を作りながら決め、核の領域とデモの流れの機能を表で分けた。
5. 改善案: `.agents/skills/verify-pelway/features/README.md` の「棚卸し（週次ループへの相乗り）」に「ずれを見つけたときに改善ループの候補と別 Issue のどちらを選ぶかの基準」を、週次の運用が回り始めて事例が溜まったら足す。

使ったスキル: implement-issue、writing-for-agents、ja-text-communication

## 失敗の筋の見直し（round 2）

変化なし（理由: round 2 の修正は、round 1 のレビューで指摘された map の記述の誤り（案内したテストの対象・verify-run の段が実際に確かめる内容・遷移の条件・署名対象の範囲など）をコードに合わせて直すもので、受け入れ条件と確かめ方の追加・変更を伴わないため）。レビューで明らかになった筋として「map が案内する確かめ方（テストの名前フィルタ・verify-run の段）が実際にその条件を検査しない」があるが、これは受け入れ条件の失敗ではなく map の記述の誤りであり、round 2 の修正そのもので潰した。

## 実装者メモ（round 2）

対象 head: 30d125efd7f6512af0e7fd6fa1f9c9522a6c11e6

1. 詰まった箇所: 手順 9: round 1 の must-fix 10 件の大半が「map が案内する確かめ方（テストの名前フィルタ・verify-run の段）が実際にその条件を検査しない」種類で、round 1 でテスト名や段の検査内容を 1 件ずつコードに突き合わせる確認が足りなかったことが分かった。round 2 では指摘ごとに引用された行（`verify-run` の段 5・10、runner `lib.rs` の利用根拠の検査とフォールバック、`ledger.rs` の冪等の照合順、`handoff.rs` のテスト、`checkpoint.rs` の署名対象）を読んで確認してから直した。HTTP の引き継ぎテストは拒否時に台帳の担当戻しまで照合していたため、レビュー指摘どおり検査失敗（4xx）時の状態の未照合と拒否時の状態照合を書き分けた。コミットを素の `git commit` で作り push を拒否されたため、`scripts/agent-gh dev git commit` で作り直した。
2. 曖昧だった文: 「コミットの前に map の記述がコードの実際とずれていないことを確かめる。」（`.agents/skills/implement-issue/SKILL.md` 手順 4、この PR で足した文）
3. 仮定と解釈: 「コードの実際」が main か PR のコミットかを round 1 で決めていなかったことが README の規約の衝突（must-fix）につながったと解釈し、「基点は作業開始時の main、同じ PR で更新するときの事実と証拠は PR のコミットに合わせる」と書いた。棚卸しの点検の上限は時刻ではなく main の先頭のコミットで引き継ぐと決めた（同じ時刻のマージの取りこぼしと、マージコミットとの対応付けの曖昧さを避けるため）。初回の起点は点検開始の 7 日前とした（週次の周期に合わせる）。選ばなかった解釈: 報告 PR のマージ時刻を起点にする形（レビュー指摘のとおり取りこぼしがある）。
4. 足りなかった情報・検証手段: cargo test の名前フィルタがどのテストを選ぶかは、`cargo test --lib <フィルタ> -- --list` などで実際に確かめられた。round 1 ではテストの置き場（handoff.rs の単体テストか ledger.rs か）をファイル名から推測で書き、フィルタが対象を選ばない案内になった。
5. 改善案: `.agents/skills/verify-pelway/features/README.md` の「規約」に「map に確かめ方（テスト名・verify-run の段）を書くときは、そのテストや段が実際にその条件を検査することをテストのコードか一覧の出力で確かめてから書く」を足す（round 1 のずれの大半の再発防止）。

使ったスキル: implement-issue、writing-for-agents、ja-text-communication

## 失敗の筋の見直し（round 3）

変化なし（理由: round 3 の修正も round 2 のレビュー指摘（棚卸しの上限を列挙前に固定する順序、進捗行ごとの検証状況、`client_msg_id` の応答での省略、`Stopped` の完了失敗の経路）をコードに合わせるもので、受け入れ条件と確かめ方の追加・変更を伴わないため）。ただし「map の記述が実際の検証内容やコードとずれる」筋は 2 round 続いた同じ種類と判断し、implement-issue 手順 9 の決まりに従って、指摘された経路だけでなく全経路に当てる決まりを決めた（実装者メモ round 3 の「仮定と解釈」）。

## 実装者メモ（round 3）

対象 head: 5b1650e33b530c3fe19993ff9d5b94ef69fa7104

1. 詰まった箇所: 手順 9: round 2 の must-fix 4 件のうち 2 件（固定の進捗行の検証状況、`Stopped` の経路の網羅）が round 1 と同じ「map の記述が実際の検証内容やコードとずれる」種類で、2 round 続いたと判断した。決まりどおり指摘された経路だけでなく、その種類の全経路に当てる決まりを決め（下の 3）、全 map の未検証だった主張（runner のテストが確かめる遷移の範囲、HTTP のハンドラの `send_log` と監査出来事の条件）をコードに突き合わせた。その結果、task-state の案内で「失敗で `Stopped`」とだけ書いていた行が、確かめられているのは利用根拠なしの経路だけで完了の失敗の経路のテストは無いことが分かり、行ごとの事実に書き分けた。
2. 曖昧だった文: 「同じ種類の must-fix が 2 round 続いたら（同じ種類かは自分で判断する）、指摘された経路だけを直さず、その種類の全経路に当てる決まりを決めてから直し」（`.agents/skills/implement-issue/SKILL.md` 手順 9）
3. 仮定と解釈: 「同じ種類か」は、指摘の直し方が同じ構造か（map の文をコード・テストの実際に合わせる）で判断した。round 1 の 10 件と round 2 の 2 件はどちらも「書いた側がテストやコードが実際に確かめる内容まで辿らずに map の記述を書いた」ことが根にあるため同じ種類と判断した。「全経路に当てる決まり」は、map に書く事実の記述（型・条件・検証内容）は出典（コードの行・テストのアサーション）まで辿って確かめ、検証の案内にはそのテストや段が実際にアサートすることだけを書き、確かめるテストが無い経路は「確かめるテストは無い」と明記する、と決めた。この round で残っていた未検証の主張に当てはめて確認を完了した。選ばなかった解釈: 指摘のあった 2 ファイルだけを精査する形（同じ種類がほかの map にも残るため）。
4. 足りなかった情報・検証手段: HTTP の応答が返す型は contract の `Message` ではなく内部の `StoredMessage` で、`client_msg_id` は `None` のとき応答の JSON に鍵が出ない。応答の形はテストのアサーションだけでは分からず、ハンドラのコードとシリアライズの設定を読む必要があった。
5. 改善案: `docs/agents/command-team-details.md` のように順序が意味を持つ手順を書くときは、「先に X を固定し、その X を入力として Y を列挙する」のようにステップ間の入力・出力の依存を明記する書き方を writing-for-agents 系の規約に足す（round 2 の must-fix 1 のような、上限を列挙の後に固定する順序の誤りの再発防止）。

使ったスキル: implement-issue、writing-for-agents、ja-text-communication
