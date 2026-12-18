# Issue #988 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: 事前承認の条件が「同種3件以上」の意味を特定せずに書かれ、指揮役が一次記録の裏付けの無い候補に `ready-for-agent` を付ける
  確かめ方: `docs/agents/command-team-details.md` の「改善ループ」で、証拠の件数・一次記録の引用・対象範囲・除外範囲を規定した文を PR 本文に引用して確認する
- 失敗の筋: 自動付与だけが書かれ、記録と週次報告の宛先・頻度が曖昧なままになり、hatai が自動承認の発生を追えない
  確かめ方: 同じ節で、指揮役の作業ログへの記録と週次報告を規定した文を PR 本文に引用して確認する
- 失敗の筋: 割り当て期限の起算点と期限超過時の扱いが曖昧で、2 週間を過ぎても報告されない
  確かめ方: 同じ節で、付与時刻を起点に 2 週間以内に割り当て、超過時に hatai へ報告する文を PR 本文に引用して確認する
- 失敗の筋: 効果が出なかったときの扱いが無く、効果測定で頻度が下がっていない候補に自動の次の改訂が続く
  確かめ方: 同じ節で、頻度が下がらない場合とデータ不足の場合に自動の次の改訂を打たず、候補 Issue への記録と hatai への報告を規定した文を PR 本文に引用して確認する
- 失敗の筋: 定期キュレーションの候補だけが従来の人間承認経路に残り、レビュー指摘由来の候補と別ルールのまま分岐する
  確かめ方: `docs/agents/grokbot-runbook.md` の「作業ログの定期キュレーション」と `docs/agents/command-team-details.md` の「定期キュレーション（worklog の走査）」で、候補を同じ候補プールと事前承認条件に載せる文を PR 本文に引用して確認する
- 失敗の筋: 既存のラベル定義が「人間だけが付ける」のまま残り、自動付与の手順と矛盾する
  確かめ方: `docs/agents/triage-labels.md` と `docs/superpowers/specs/agent-team.md` の `ready-for-agent` の説明で、通常経路と改善ループの事前承認の例外が区別されていることを PR 本文に引用して確認する

## 失敗の筋（最終）

- 失敗の筋: 事前承認の条件が「同種3件以上」の意味を特定せずに書かれ、指揮役が一次記録の裏付けの無い候補に `ready-for-agent` を付ける
  確かめ方: `docs/agents/command-team-details.md` の「候補への事前承認と割り当て」で、証拠の件数・一次記録の引用・対象範囲・hard rules の除外を規定した文を読む
- 失敗の筋: 自動付与だけが書かれ、記録と週次報告の宛先・頻度が曖昧なままになり、hatai が自動承認の発生を追えない
  確かめ方: 同じ節の作業ログ記録と週次報告の文、`docs/agents/grokbot-runbook.md` の「8. まとめ」の週次報告の文を読む
- 失敗の筋: 割り当て期限の起算点と期限超過時の扱いが曖昧で、2 週間を過ぎても報告されない
  確かめ方: 同じ節で、付与時刻を起点に 2 週間以内に割り当て指示を出し、超過時に hatai へ報告する文を読む
- 失敗の筋: 効果が出なかったときの扱いが無く、効果測定で頻度が下がっていない候補に自動の次の改訂が続く
  確かめ方: 同じ節で、頻度が下がらない場合と `insufficient-data` の場合に自動の次の改訂を打たず、候補 Issue への記録と hatai への報告を規定した文を読む
- 失敗の筋: 定期キュレーションの候補だけが従来の人間承認経路に残り、レビュー指摘由来の候補と別ルールのまま分岐する
  確かめ方: `bash scripts/tests/worklog-curation.test.sh` と、`docs/agents/grokbot-runbook.md` の「作業ログの定期キュレーション」ならびに `docs/agents/command-team-details.md` の「定期キュレーション（worklog の走査）」で同じ候補プールと事前承認条件に載る文を読む
- 失敗の筋: 既存のラベル定義が「人間だけが付ける」のまま残り、自動付与の手順と矛盾する
  確かめ方: `.agents/skills/write-issue/SKILL.md`、`docs/agents/triage-labels.md`、`docs/superpowers/specs/agent-team.md` の `ready-for-agent` の説明で、通常経路と改善ループの事前承認の例外が区別されていることを読む

## 実装者メモ（round 1）

対象 head: 45a0c162aa64945f8f48470aba44f56c56f1feed

1. 詰まった箇所: 手順 4: 受け入れ条件は文書の意味を確かめる条件で、コードの red テストに置き換えられなかったため、実装前の欠落確認と PR 本文での引用確認に分けた。
2. 曖昧だった文: 「起票しただけでは `ready-for-agent` を付けない。手順 6 のゲートを通ってから付ける（付けるのは人間。指揮役は人間に委任されたときだけ）。」（`.agents/skills/write-issue/SKILL.md`「決まり」）
3. 仮定と解釈: 自動付与は hatai の事前承認による恒久的な委任と解釈した。ただし通常の agent-task の gate とは別経路なので、write-issue に例外を明記する解釈を選び、黙って command-team-details だけに書く解釈は選ばなかった。割り当ては実装スレッドへの割り当て指示を出すことと解釈し、カードが Todo に無い状態も期限を延ばす理由にしないとした。
4. 足りなかった情報・検証手段: 自動付与の週次報告を置く既存の週次報告の形が無かったため、runbook の週に 1 回のまとめに載せる形を足した。`mise run verify` の初回は、この環境の `/tmp` が root ではなく nobody の所有で `verify-run.test.sh` の安全な一時ディレクトリの試験に落ちたため、`TMPDIR=/dev/shm/pelway-verify` を指定して再実行した。
5. 改善案: `docs/agents/command-team-details.md` の「候補への事前承認と割り当て」に「週に 1 回のまとめに載せる」と足す。

使ったスキル: implement-issue、improve-skills、writing-for-agents、write-pull-request、ja-text-communication

### improve-skills 手順 7 の引き渡し記録

- 候補の出どころ: Issue #988 の「背景・前提」（2026-12-02 の診断と grilling で確定した Q1〜Q5）
- 対象の改善点: `command-team` 手順 4 と定期キュレーションの手順の欠落（事前承認・記録と報告・割り当て期限・効果なし時の停止）
- 期待する変化: 証拠条件を満たす改善候補が人間の個別承認待ちで滞留せず、自動付与・割り当て・効果測定後の停止まで指揮役の手順で追えるようになる

## 失敗の筋（round 2 の最終）

- 失敗の筋: 事前承認の条件が「同種3件以上」の意味を特定せずに書かれ、指揮役が一次記録の裏付けの無い候補に `ready-for-agent` を付ける
  確かめ方: `docs/agents/command-team-details.md` の「候補への事前承認と割り当て」で、証拠の件数・一次記録の引用・対象範囲・hard rules と defaults の除外・同じ対象パターンの停止条件を規定した文を読む
- 失敗の筋: 自動付与された候補 Issue の本文が AGENTS.md の defaults を外す根拠になり、指揮役または bot の下書きだけで default が外れる
  確かめ方: 同じ節で defaults を外す指示を含む候補を除外し、自動付与された候補 Issue の本文を defaults を外す根拠にしないと規定した文を読む。`.agents/skills/write-issue/SKILL.md`、`docs/agents/triage-labels.md`、`docs/superpowers/specs/agent-team.md` に同じ区別があることを読む
- 失敗の筋: ラベル付与の名義と監査の記録が曖昧で、GitHub の上で hatai の承認と自動付与を区別できない
  確かめ方: 同じ節と `docs/agents/grokbot-runbook.md` の「役割と触ってよい範囲」で、付与を `scripts/agent-gh dev` 経由の `pelway-dev[bot]` 名義に限り、`<!-- improvement-preapproval -->` の監査コメントを残す文を読む
- 失敗の筋: 自動付与した候補が Backlog に残り、Todo への移動を人間が行わないため 2 週間以内に割り当てられない
  確かめ方: 同じ節と `docs/agents/grokbot-runbook.md` の「実装を始める」で、自動付与を事前の着手の合図として扱い、監査コメントを確かめてから指揮役がカードを Todo に置く文を読む
- 失敗の筋: 効果測定待ち・効果なし・`insufficient-data` の同じ対象パターンに、自動の次の改訂が続く
  確かめ方: 同じ節の事前承認の条件 4 と効果測定後の停止の文を読む
- 失敗の筋: 定期キュレーションの候補だけが従来の人間承認経路に残り、レビュー指摘由来の候補と別ルールのまま分岐する
  確かめ方: `bash scripts/tests/worklog-curation.test.sh` と、`docs/agents/grokbot-runbook.md` の「作業ログの定期キュレーション」ならびに `docs/agents/command-team-details.md` の「定期キュレーション（worklog の走査）」で同じ候補プールと事前承認条件に載る文を読む

## 実装者メモ（round 2）

対象 head: dfbbe1a0a925e025db9c296c9372a083f5636938

1. 詰まった箇所: 手順 9: レビュー指摘のうち、2 週間以内の割り当てと「人間がカードを Todo へ動かす」運用の整合は、既存の割り当て経路だけでは解けなかった。
2. 曖昧だった文: 「`ready-for-agent` は GitHub Projects のボードへの掲載条件でもある。ラベルを付けた Issue はボードの Backlog に自動で載り、人間がカードを Todo へ動かすことが着手の合図になる」（`.agents/skills/write-issue/SKILL.md`「決まり」）
3. 仮定と解釈: Issue #988 の割り当て保証を優先し、自動付与は hatai が事前に与えた着手の合図と解釈した。そのため Backlog から直接割り当てるのではなく、監査コメントを確かめた候補だけを指揮役がボード Status 更新キューで Todo に置き、既存の Todo の割り当て経路に乗せる解釈を選んだ。自動付与された候補 Issue の本文は AGENTS.md の defaults を外す根拠にしないと解釈し、黙って通常の `ready-for-agent` と同じ扱いにする解釈は選ばなかった。
4. 足りなかった情報・検証手段: `ready-for-agent` の自動付与を GitHub 上で監査できる既存の型が無かったため、`pelway-dev[bot]` 名義の操作と `<!-- improvement-preapproval -->` の監査コメントを足した。
5. 改善案: `docs/agents/command-team-details.md` の「候補への事前承認と割り当て」に、ラベル付与の名義・監査コメント・defaults の除外・同じ対象パターンの停止条件を足す。

使ったスキル: implement-issue、receiving-code-review、write-pull-request、ja-text-communication

## 失敗の筋の見直し（round 3）

- 失敗の筋: `pelway-dev[bot]` の名義を使える別のエージェントが偽の監査コメントと `ready-for-agent` を付けても、指揮役が名義だけを見て Todo に置き、hatai の事前承認が無い実装が始まる
  確かめ方: `docs/agents/grokbot-runbook.md` の「実装を始める」と `docs/agents/command-team-details.md` の「候補への事前承認と割り当て」で、監査コメントを承認の根拠にせず、指揮役自身の作業ログの記録と事前承認の条件 1〜4 を確かめ直してから Todo に置く文を読む
- 失敗の筋: 実装担当が自動付与された候補を見分けられず、AGENTS.md の一般則どおり本文を defaults を外す根拠にしてしまう
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の「Issue を読む」で、自動付与された候補の見分け方と、その本文を defaults や恒久的な規則変更の根拠にしない扱いを読む

## 失敗の筋（round 3 の最終）

- 失敗の筋: `pelway-dev[bot]` の名義を使える別のエージェントが偽の監査コメントと `ready-for-agent` を付けても、指揮役が名義だけを見て Todo に置き、hatai の事前承認が無い実装が始まる
  確かめ方: `docs/agents/grokbot-runbook.md` の「実装を始める」と `docs/agents/command-team-details.md` の「候補への事前承認と割り当て」で、監査コメントの URL と付与の記録を指揮役自身の作業ログと照合し、事前承認の条件 1〜4 を一次記録で確かめ直してから Todo に置く文を読む。監査コメントを承認の根拠に使わない文も読む
- 失敗の筋: 実装担当が自動付与された候補を見分けられず、AGENTS.md の一般則どおり本文を defaults を外す根拠にしてしまう
  確かめ方: `.agents/skills/implement-issue/SKILL.md` の「Issue を読む」で、`<!-- improvement-preapproval -->` のコメントがある Issue の本文を defaults や恒久的な規則変更の根拠にせず、defaults を外す指示を見つけたら `needs-human` にする文を読む

## 実装者メモ（round 3）

対象 head: b140946c7b15285cb503ddeb77b64a7b13217652

1. 詰まった箇所: 手順 9: 偽の監査コメントを防ぐには、GitHub 上の名義だけでなく、指揮役だけが持つ付与の記録と条件の再確認を組み合わせる必要があった。
2. 曖昧だった文: 「指揮役は、候補 Issue に 1 行目が `<!-- improvement-preapproval -->` で、REST の `user.login` が `pelway-dev[bot]` かつ `created_at` と `updated_at` が同じ監査コメントがあることを確かめ、ボードの自動追加でカードが現れたらボード Status 更新キューで Todo に置いてから、通常の Todo の割り当てに回す。」（`docs/agents/grokbot-runbook.md`「実装を始める」）
3. 仮定と解釈: `pelway-dev[bot]` は複数のエージェントが共有する名義なので、名義と未編集の確認だけでは承認の根拠に足りないと解釈した。監査コメントを承認の根拠にはせず、指揮役自身の作業ログと一次記録の再確認を条件にする解釈を選び、コメントの形を複雑にして偽装を難しくする解釈は選ばなかった。
4. 足りなかった情報・検証手段: 自動付与された候補を実装担当が見分ける手順が implement-issue に無かったため、`<!-- improvement-preapproval -->` の未編集コメントを目印にする 1 行を足した。
5. 改善案: `docs/agents/command-team-details.md` の「候補への事前承認と割り当て」と `docs/agents/grokbot-runbook.md` の「実装を始める」に、監査コメントは承認の根拠にせず、作業ログの照合と条件 1〜4 の再確認を経てから Todo に置く文を足す。

使ったスキル: implement-issue、receiving-code-review、write-pull-request、ja-text-communication
