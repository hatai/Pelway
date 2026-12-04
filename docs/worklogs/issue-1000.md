# Issue #1000 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: `.trunk/trunk.yaml` が無く、Trunk Merge Queue が `mise run verify` を必須チェックとして読めない。
  確かめ方: `python3 .pelway-verify/issue-1000/validate_issue_1000.py` で `trunk_config` が失敗することを見る。
- 失敗の筋: `verify.yml` が `trunk-merge/**` への push で動かず、Trunk の Push-Triggered モードが待つ `mise run verify` が報告されない。また、coverage が `trunk-merge/**` の push でも走り、main か PR を前提にする octocov が失敗しうる。
  確かめ方: 同じコマンドで `verify_triggers` と `verify_context_jobs` が失敗することを見る。
- 失敗の筋: `verify` の `workflow_run` 通知が `trunk-merge/**` の run でも Grok Bot へ送られ、マージキューの内部実行を PR の出来事として扱ってしまう。
  確かめ方: 同じコマンドで `notify_trunk_skip` が失敗することを見る。
- 失敗の筋: 切替手順書が無く、hatai の手作業・戻し方・動作確認をレビューできない。
  確かめ方: 同じコマンドで `migration_doc` が失敗することを見る。

## 失敗の筋（最終）

- 失敗の筋: `.trunk/trunk.yaml` の `required_statuses` が workflow の job 名とずれ、Trunk が完了を待つチェックを見つけられない。
  確かめ方: `python3 .pelway-verify/issue-1000/validate_issue_1000.py` の `trunk_config` と `verify_required_status_name`。
- 失敗の筋: `trunk-merge/**` の push で `verify` が起動しない、または `pr-size`・coverage のような PR / main 前提の job まで走って失敗する。
  確かめ方: 同じコマンドの `verify_triggers` と `verify_context_jobs`。
- 失敗の筋: キューの内部 run が Grok Bot に通知され、通常の PR の出来事と混ざる。
  確かめ方: 同じコマンドの `notify_trunk_skip`。
- 失敗の筋: 手順書の切替順や戻し方が不足し、Kodiak と Trunk を同時にマージ実行者にしてしまう。
  確かめ方: 同じコマンドの `migration_doc` と `docs/agents/trunk-merge-queue-migration.md` の「切替の順番」「動作確認」。
- 外した筋: Trunk へ実際に PR を投入したときの障害。この Issue はリポジトリ側の準備までで、実地確認は手順書の「動作確認」に分ける。

## 実装者メモ（round 1）

対象 head: c1f11a0be25fb4142a3c0077fe4347385a98b265

1. 詰まった箇所: 手順 4: 受け入れ条件の確かめ方の一部が文書の内容確認で、scripts/ 以下を差分に入れられない条件と両立させる必要があった。コミットしない一時検証スクリプトを `.pelway-verify/issue-1000/` に置き、red と green を同じコマンドで記録した。手順 6: 既定 TMPDIR の verify は sandbox の `/tmp` 所有者で `verify-run.test.sh` に落ち、自分所有の TMPDIR では `conductor-watch-ensure.test.sh` だけが残った。変更を退避した同じ木でも単体実行が同じ 2 件で落ちたため、既知の環境起因と切り分けた。
2. 曖昧だった文: 「6. **hatai の手作業 C**: Kodiak の GitHub App のアンインストール（手順 5 が main に入ったあと）」（Issue #1000 の「切替の順番」）
3. 仮定と解釈: 手作業の一覧で C が Merge Queue の設定を指す本文のほうを正とし、Kodiak のアンインストールは一覧に不足している最終作業と解釈した。選んだ解釈: 手順書に手作業 E を足し、手順 6 から E へ対応させる。選ばなかった解釈: 手順 6 の「C」の表記だけを優先して Merge Queue の設定とアンインストールを同じ節に混ぜる。
4. 足りなかった情報・検証手段: Trunk の draft PR が使う head ブランチ名は公式文書の抜粋だけでは確定できないため、`trunk-merge/` 接頭辞と `trunk-io[bot]` の両方を通知 skip の条件にした。実際の Trunk 実行はこの Issue の範囲外なので、GitHub Actions の式と静的 lint での確認にとどまる。
5. 改善案: `.agents/skills/write-issue/SKILL.md` の「受け入れ条件の書き方」に「手順書へ写す番号やラベルの対応は、Issue 本文内で同じ名前が 2 つの意味に使われていないかを確かめる」を足す。

使ったスキル: implement-issue, brainstorming, ja-text-communication, stop-ai-slop-jp, diagnosing-bugs
