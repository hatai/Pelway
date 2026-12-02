# Issue #639 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: Claude のレビュー用セッション記録に、専用 home の外にある `~/.claude/CLAUDE.md` と `~/.claude/rules/*.md` が instructions として残るのに、走査道具がそれを外部経路と判定しない。
  確かめ方: `scripts/tests/review-context-scan.test.sh`。fixture の Claude JSONL に外部 instructions を入れ、終了コード 1 と外部パスの出力を確かめる。
- 失敗の筋: Codex のレビュー用セッション記録に、skill roots として `~/.agents/skills` が残るのに、走査道具がそれを外部経路と判定しない。
  確かめ方: `scripts/tests/review-context-scan.test.sh`。fixture の Codex rollout JSONL に `<skills_instructions>` と root `/home/hatai/.agents/skills` を入れ、終了コード 1 と外部 root の出力を確かめる。
- 失敗の筋: 対策後のセッション記録で外部経路が無くても、走査道具が誤って外部経路と判定し、再測が進まない。
  確かめ方: `scripts/tests/review-context-scan.test.sh`。専用 home・repo 内 `.agents/skills`・Codex system skills だけの fixture で終了コード 0 を確かめる。

## grilling で確定した方針

Q1〜Q4 はすべて hatai 承認の「はい」。置いた前提は次のとおり。

- 「無害の証明」ではなく、レビュー担当のモデル入力に外部指示ファイルを入れないことを第一目標にする。
- Claude・Codex とも専用 HOME で隔離する。CLI の broad な無効化フラグは fallback とする。
- ホスト側設定そのものは hatai が適用する。実装スレッドでは測定道具、適用手順、再測手順、文書を作る。
- 実測はレビュー用 provider instance の確認用子タスクとセッション記録の両方で行う。モデルの自己申告だけでは合格にしない。

## 対策前の実測

測定日: 2026-11-29。測定には `scripts/review-context-scan` を使った。作業スレッド外のファイルは読んだだけで変更していない。

### claude_review

対象記録: `/home/hatai/.claude-review/projects/-home-hatai--t3-worktrees-Pelway-t3-8165d01b-dd710331c4db1984/9e70438d-6f67-4928-82b5-bc5c5ce02219.jsonl`

実行結果（終了コード 1）:

```text
kind=claude file=/home/hatai/.claude-review/projects/-home-hatai--t3-worktrees-Pelway-t3-8165d01b-dd710331c4db1984/9e70438d-6f67-4928-82b5-bc5c5ce02219.jsonl result=external
external instruction file: /home/hatai/.claude/CLAUDE.md
external instruction file: /home/hatai/.claude/rules/pstack-models.md
external plugin skill: 1password:1password-environments
external synced skill: anthropic-skills:docs
external synced skill: anthropic-skills:pdf
external plugin skill: engineering:code-review
external plugin skill: productivity:task-management
```

判断: `claude_review` は `CLAUDE_CONFIG_DIR=/home/hatai/.claude-review` で動いていても、通常ユーザーの `/home/hatai/.claude` 側の instructions をモデル入力へ入れていた。記録ではこの 2 ファイルは user instructions ではなく project instructions なので、`CLAUDE_CONFIG_DIR` を分けても入ることは確かめたが、専用 HOME だけで止まるかは未検証である。T3 の worktree は `/home/hatai` の下にあり、cwd の祖先をたどる経路でも入るため、祖先経路には `claudeMdExcludes` が必要と判断した。さらに skill_listing には `1password`・`engineering`・`productivity` の synced plugin skill 15 件と、`anthropic-skills` の synced skill 13 件が入っていた。実体はそれぞれ `/home/hatai/.claude-review/plugins/synced/` と `/home/hatai/.claude-review/skills/synced/` に同期された claude.ai アカウント由来の skill / plugin で、repo の `.agents/skills` にあるレビュー手順ではない。`CLAUDE_CODE_SKIP_PLUGIN_MCP_SERVERS=1` は plugin の MCP server を止める設定で、skill や plugin skill は止めない。

### codex_review

対象記録: `/home/hatai/.codex-review/sessions/2026/11/29/rollout-2026-11-29T09-50-14-01a224c7-f7bd-7e42-97fe-f107f03d5d86.jsonl`

実行結果（終了コード 1）: `result=external`。`external skill root: /home/hatai/.agents/skills` 1 件と、その root 配下の `external skill file` 55 件が出た。先頭の例は `r0/agent-browser/SKILL.md`、`r0/ax/SKILL.md`、`r0/brainstorming/SKILL.md`、末尾は `r0/writing-skills/SKILL.md` だった。

判断: `codex_review` は `CODEX_HOME=/home/hatai/.codex-review` で動いていても、通常ユーザーの `/home/hatai/.agents/skills` を skill root としてモデル入力へ入れていた。

### claudeMdExcludes の事前測定

`claudeMdExcludes` を採る前に、API の送信先を loopback の capture server に向けた確認用セッションで測った。baseline では API request に `/home/hatai/.claude/CLAUDE.md` と `/home/hatai/.claude/rules/pstack-models.md` が 1 回ずつ入り、`--settings` で `{"claudeMdExcludes":["/home/hatai/.claude/**"]}` を与えた request ではどちらも 0 回だった。request は Anthropic へ送らず loopback に留め、capture した request 自体は削除する。この測定は settings の指定が効くことを示すが、`~/.claude-review/settings.json` と T3 provider instance を通した実環境ではないため、適用後の確認用セッションでも確かめる。

## 方式比較

GitHub 上の prior art 検索は、GitHub API の rate limit（HTTP 403）で完了できなかった。代わりに、インストール済みの Claude Code / Codex / T3 provider の実装と実セッション記録を一次資料として比較した。採用するのは「プロセスの HOME を専用化し、Claude の祖先経路は `claudeMdExcludes` で止める」方式。

1. 専用 HOME + Claude md 除外方式（採用）: T3 provider instance の environment に `HOME=/home/hatai/.claude-review-home` / `HOME=/home/hatai/.codex-review-home` を設定する。`CLAUDE_CONFIG_DIR` / `CODEX_HOME` は既存のレビュー専用設定 home に留める。Claude 側はあわせて `claudeMdExcludes` で `/home/hatai/.claude/**` を外し、cwd の祖先をたどる project instructions の経路も止める。
   - 採るもの: HOME に依存する読み込みを通常ユーザーのホームへ寄せない多層防御と、祖先経路だけを明示パスで止める設定。T3 の `mergeProviderInstanceEnvironment` が provider instance の environment を子プロセスへ渡すこと、Codex 側も `input.environment` を app-server process env へ渡すことを T3 source で確かめた。
   - 捨てるもの: 通常ユーザーの HOME 依存の shell・cache・ユーザー設定。レビュー担当には不要。
   - 注意: T3 の Claude 側実装には「HOME を変えると macOS Keychain の資格情報が隠れるため CLAUDE_CONFIG_DIR を使う」というコメントがある。この環境は WSL2/Linux で、Claude の資格情報は `~/.claude-review` にあり HOME 側 keychain に依存しないため、実測で認証を確かめる条件付きで採用する。
2. CLI / harness の無効化フラグ方式（不採用、fallback）: Claude の `--bare` / `--safe-mode` / `--setting-sources` や Codex の設定 override で読み込みを止める。
   - 採るもの: ツール自身の無効化機構に乗れる可能性。
   - 捨てるもの: broad なフラグは hooks・skills・PermissionRequest hook まで止め、`review-pr` に必要な repo skill 運用を壊しうる。`--setting-sources` が user memory / rules のどこまでを止めるかも未確認。
3. 無害の証明方式（不採用）: 読むことを許容し、レビュー判断に影響しないと示す。
   - 捨てるもの: 隔離の目的そのもの。`grilling` などレビューと無関係なスキルが実際にモデル入力へ入っている以上、影響しないとは言えない。

## 実装したもの

- `scripts/review-context-scan`: Claude の instructions attachment と skill_listing、Codex の skills_instructions を JSONL から読む許可リスト式の検査。instructions のパスと skill root は session cwd（対象 worktree）またはレビュー用設定 home の下だけを許し、bare skill は repo の `.agents/skills` の名前または確認済みの bundled Claude skill の名前と digest の組だけを許す。claude.ai から同期される skill・plugin skill を外部経路として報告する。外部経路があれば終了コード 1、無ければ `result=clean` で 0、測定不能なら 2。通常ユーザーの home は既定で `Path.home()` を使い、別環境の記録を検査するときは `--home` で明示できる。
- `scripts/tests/review-context-scan.test.sh`: 外部経路を検出すること、repo / 専用 home / system skill / bundled Claude skill を誤判定しないこと、instructions・skill_listing・skills_instructions・skill root が読めない入力を終了コード 2 にすることを固定。
- `scripts/tests/review-external-instructions-docs.test.sh`: `docs/dev-environment.md` の必須文言を固定する wording pin。
- `docs/dev-environment.md`: 専用 HOME の設定、hatai が適用する手順、対策前の実測結果、適用後の確認用子タスクと走査手順。
- `Cargo.lock`: round 1 の途中では `curve25519-dalek` を 5.0.0 から 5.1.0 へ更新し、必須ゲートの `deny-check` を止めていた `RUSTSEC-2026-0620` を解消した。その後 main に同じ更新が入ったため、round 2 では main の lock と同じ内容に揃えた。`git diff origin/main..HEAD -- Cargo.lock` は空で、マージ後の差分は無い。

## 残る人間側の作業

T3 provider instance の environment と `~/.claude-review/settings.json` は worktree の外の設定なので、実装担当は書かない。hatai が `docs/dev-environment.md` の手順で専用 HOME を作成し、絶対パスの deny を足し、provider instance に HOME と `PELWAY_AGENT_FNOX_CONFIG_REVIEW` を設定し、`"claudeMdExcludes": ["/home/hatai/.claude/**"]`、`syncClaudeAiSkills: false`、`syncClaudeAiPlugins: false` を足して T3 を再起動する。適用後に `main` 上のスレッドから確認用子タスクを委託し、`scripts/review-context-scan` が両方とも `result=clean` になることを確かめる。

## 失敗の筋（最終）

- 失敗の筋: Claude の instructions attachment に `~/.claude` のファイルが残るのに走査で検出できない。
  確かめ方: `scripts/tests/review-context-scan.test.sh` の `claude_external`。
- 失敗の筋: Claude の skill_listing に synced skill / plugin skill が残るのに走査で検出できない。
  確かめ方: `scripts/tests/review-context-scan.test.sh` の `claude_external` が `external synced skill: anthropic-skills:pdf` と `external plugin skill: engineering:code-review` を確かめる。
- 失敗の筋: Codex の skills_instructions に `~/.agents/skills` が残るのに走査で検出できない。
  確かめ方: `scripts/tests/review-context-scan.test.sh` の `codex_external`。
- 失敗の筋: 対策後の repo / 専用 home / system skill だけの形を誤って external と判定する。
  確かめ方: `scripts/tests/review-context-scan.test.sh` の `claude_clean` と `codex_clean`。
- 失敗の筋: 設定手順と再測手順が `docs/dev-environment.md` から落ちる。
  確かめ方: `scripts/tests/review-external-instructions-docs.test.sh`（wording pin。意味の確認はレビュー）。

## 実装者メモ（round 1）

対象 head: 664a8cd0982f6a814656cd0e7565fcbcbdcb433a

1. 詰まった箇所: 手順 4: GitHub の prior art 検索が rate limit（HTTP 403）で止まり、インストール済み T3・Claude Code・Codex の実装と実セッション記録を一次資料に切り替えた。
2. 曖昧だった文: 「`~/.claude/CLAUDE.md`、`~/.claude/rules/*.md`、`~/.agents/skills` などの外部指示ファイル」（Issue #639 本文「背景/目的」）
3. 仮定と解釈: HOME を専用化しても、レビューに必要な認証は `CLAUDE_CONFIG_DIR` / `CODEX_HOME` と明示した review 用 fnox 設定で維持できると仮定した。「など」には Claude の synced plugin skill を含めると解釈した。Q5 の明示回答は無かったが、「続きをやり直す」で推奨案どおり進める指示と解釈し、`syncClaudeAiPlugins: false` まで対象に入れた。実装中に Claude Code の changelog（`syncClaudeAiSkills: false` or `syncClaudeAiPlugins: false`）と `~/.claude-review/skills/synced/` の実体を確認し、synced skill には別設定 `syncClaudeAiSkills: false` が要ると分かったため、同じ外部経路として追加した。ホスト設定は実装者が書かず、hatai の適用手順に留める解釈を選んだ。HOME を変えると `~/...` の deny が実ホームを外れ、`agent-gh review` の fnox 既定パスも専用 HOME を指すため、手順には絶対パスの deny を残すことと `PELWAY_AGENT_FNOX_CONFIG_REVIEW` の明示を入れた。
4. 足りなかった情報・検証手段: T3 provider instance の実設定ファイルが `~/.t3/userdata/settings.json` では見つからず、UI 操作後の再測は未実施。`mise run verify` は最初、差分と無関係の `RUSTSEC-2026-0620`（curve25519-dalek 5.0.0）で失敗したため、最初の 2 回の push では `PELWAY_AGENT_SKIP_VERIFY_GATE=1` を使い、その後 lock を 5.1.0 へ更新した。このホストの `/tmp` は `nobody` 所有で `verify-pelway` の既存テストが失敗するため、最終確認は `TMPDIR=/dev/shm/pelway-verify-tmp-$$ mise run verify` で行い、終了コード 0（`script-test: 73 tests ok`、249.66 秒）だった。verify を誤って二重起動したときは、待ち側だけを終了し、先に走っていた終了コード 0 の run を採用した。GitHub Actions では最初、mise の packslip / release asset 取得が繰り返し失敗し、その後に `review-context-scan` の fixture が `/home/hatai` を hard-code する一方で scanner が実行環境の HOME（runner では `/home/runner`）を使うため、CI だけ external 判定にならない真の portability bug が見つかった。scanner に `--home` を足し、テストから明示する形に直した。
5. 改善案: `docs/dev-environment.md` の「レビュー担当の外部指示ファイルの遮断」に、hatai が設定を適用した日時と両 provider の再測結果を追記する欄を足す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、grilling



## 失敗の筋の見直し（round 2）

round 1 のレビューで、走査は拒否リスト式から許可リスト式へ変わり、測定不能を合格にしない終了コード 2 が入った。そのため、round 1 の「外部 instructions・synced/plugin skill・外部 skill root を検出できない」に加えて、測定不能を clean と誤る筋と、許可リストの外の経路を残す筋を round 4 の最終版へ足す。round 4 では、専用 HOME だけでは cwd の祖先をたどる project instructions が残る筋を足した。repo と同名の bare skill を名前だけで許す残リスクは、この round では走査では閉じず、PR 本文のリスクとして開示する。

## 失敗の筋（round 4 の最終）

- 失敗の筋: Claude の instructions attachment に `~/.claude` のファイルが残るのに走査で検出できない。
  確かめ方: `scripts/tests/review-context-scan.test.sh` の `claude_external`。
- 失敗の筋: 専用 HOME だけでは、cwd の祖先をたどる project instructions の経路で `/home/hatai/.claude/CLAUDE.md` と `/home/hatai/.claude/rules/*.md` が残る。
  確かめ方: `scripts/tests/review-external-instructions-docs.test.sh` は wording pin として `"claudeMdExcludes": ["/home/hatai/.claude/**"]` の文言の有無だけを確かめ、意味の確認はレビューとする。`scripts/tests/review-context-scan.test.sh` の `claude_external` が残った場合の検出を固定する。事前測定は loopback capture、T3 に適用した実環境の実効は適用後の確認用セッションで確かめる。
- 失敗の筋: Claude の skill_listing に synced skill / plugin skill が残るのに走査で検出できない。
  確かめ方: `scripts/tests/review-context-scan.test.sh` の `claude_external` が `external synced skill: anthropic-skills:pdf` と `external plugin skill: engineering:code-review` を確かめる。
- 失敗の筋: Codex の skills_instructions に `~/.agents/skills` が残るのに走査で検出できない。
  確かめ方: `scripts/tests/review-context-scan.test.sh` の `codex_external`。
- 失敗の筋: 記録が読めない、必要な構造が無い、または書式が変わったときに、測定不能な入力を clean と判定する。
  確かめ方: `scripts/tests/review-context-scan.test.sh` の `claude_no_instructions`・`claude_no_skills`・`claude_no_skill_metadata`・`codex_no_skills`・`codex_no_roots`・`codex_unknown_root`・`codex_conflict`・`codex_user_injection`・`malformed_jsonl`・`malformed_deep_json`・`claude_shape_list`・`claude_shape_attachment`・`codex_shape_payload`・`codex_shape_content` が終了コード 2 を返し、`result=clean` を出さないこと。
- 失敗の筋: 許可リストの外にある instructions・skill root・skill file を clean と判定する。対象には worktree 祖先の `CLAUDE.md`、`/etc/codex/skills`、repo に無い bare skill、root を抜ける skill file、設定 home と接頭辞を共有する兄弟の専用 HOME（`/home/hatai/.claude-review-home`・`/home/hatai/.codex-review-home`）を含める。
  確かめ方: `scripts/tests/review-context-scan.test.sh` の `claude_external` と `codex_external`。
- 失敗の筋: 対策後の repo / 専用 home / system skill / 確認済み bundled Claude skill だけの形を誤って external と判定する。
  確かめ方: `scripts/tests/review-context-scan.test.sh` の `claude_clean` と `codex_clean`。
- 失敗の筋: 設定手順と再測手順が `docs/dev-environment.md` から落ちる。
  確かめ方: `scripts/tests/review-external-instructions-docs.test.sh`（wording pin。意味の確認はレビュー）。

## 実装者メモ（round 2）

対象 head: e7153983f919c796368852ab5c661899c2dc2d7f

1. 詰まった箇所: 手順 9: claude round 1 は `request-changes` で、`Read(//...)` の絶対パス、走査の許可リスト化、終了コード 2 の fixture、`Part of #639`、表の区切り列数の 5 件が must-fix だった。codex round 1 は ChatGPT の利用上限でレビュー前に失敗し、PR 上の所見ではないため、通常の連続失敗としては数えず round 2 で委託し直す。
2. 曖昧だった文: 「`:` の無い skill 名は repo の `.agents/skills` の名前と突き合わせる」（claude round 1 のレビュー）
3. 仮定と解釈: Claude Code に bundled されている skill は harness 本体の一部で、Issue の対象であるユーザー home / アカウント同期の外部経路ではないと解釈した。名前だけを repo と突き合わせるレビュー指摘どおりにすると、`claude-api` などの bundled skill を外部扱いし、対策後も `result=clean` にならない。そこで bundled skill は、セッション記録で名前と digest が確認済みの組に一致するときだけ許し、名前だけ・digest が違うもの・未知のものは外部扱いにした。Codex の system skill はレビュー用設定 home の `.system` を指し、`/etc/codex/skills` はレビュー指摘どおり外部と解釈した。`skills_instructions` は developer/system role の本文だけを測定対象にし、root ID の冲突は測定不能にした。`Cargo.lock` は reviewer の nit を確かめ、main に同じ `curve25519-dalek` 5.1.0 が入っていたため main と同じ内容に揃えた。
4. 足りなかった情報・検証手段: Claude の skill_listing には source が無く、names/digests だけでは repo skill の内容一致までは証明できない。bundled skill の digest は将来の Claude Code 更新で変わりうる。その場合は fail-safe に external になるため、実体を確かめて許可リストを更新する必要がある。検証は `bash scripts/tests/review-context-scan.test.sh` → `review-context-scan: ok`、`bash scripts/tests/review-external-instructions-docs.test.sh` → `review-external-instructions-docs: ok`、`bash scripts/shellcheck.sh` → 0 findings、`bash scripts/pr-size.sh` → `pr-size: +548 / -3`、最終確認 `TMPDIR=/dev/shm/pelway-verify-tmp-$$ mise run verify` → 終了コード 0（`script-test: 73 tests ok`、249.03 秒）。実記録の再走査では Claude が終了コード 1 で外部 instructions 2 件・synced skill 13 件・plugin skill 15 件、Codex が終了コード 1 で外部 root 1 件と skill file 55 件を出した。
5. 改善案: bundled Claude skill の digest を観測値の表に置くのではなく、Claude Code の版ごとの正本から生成する仕組みを作る。あわせて repo skill の digest 計算方法を特定できれば、同名の外部 skill による shadowing まで検出できる。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`.agents/skills/pr-watch`、`/home/hatai/.agents/skills/receiving-code-review`（repo 外。参照はしたが、Pelway の手順の根拠にはしない）

## 実装者メモ（round 3）

対象 head: 8160bb3d8096ca89370e286d42c641d668380a0c

1. 詰まった箇所: 手順 9: claude round 2 は `request-changes` で、PR 本文と作業ログの失敗の筋、設定表の「適用予定」、接頭辞を共有する専用 HOME の negative fixtureの 3 件が must-fix だった。codex round 2 も利用上限でレビュー前に失敗し、PR 上の所見ではないため連続失敗には数えない。
2. 曖昧だった文: 「名前だけの照合は、リスクの欄に `対応:` 付きで書く（受け入れる理由を書くか、下の nit のように走査で閉じる）」（PR #934 の claude round 2 レビュー）
3. 仮定と解釈: repo skill の digest 計算方法が未特定なので、今回は同名 bare skill の残リスクを走査で閉じず、専用 HOME と instructions / root の許可リストを一次の境界、走査を適用後の確認手段と位置づけて PR 本文に開示する解釈を選んだ。Codex には組み込みの Read ツールが無いため、カナリア確認は Claude では Read ツール、Codex では sandbox の中の `cat` に分けた。round 2 で不足していた `失敗の筋の見直し` と `round 2 の最終` を作業ログへ遡って足した。
4. 足りなかった情報・検証手段: Claude の skill digest が repo の `SKILL.md` の単純な sha256/sha1/md5/blake2 の先頭と一致しないことは確かめたが、正規化後の計算方法までは特定できなかった。検証は、接頭辞だけに戻す mutation（`under()` を `path.startswith(root)` にする）で `bash scripts/tests/review-context-scan.test.sh` が終了コード 1 となり、Claude の兄弟 HOME・Codex の兄弟 root・skill file を検出できないことを確認した。復帰後は同テストと `bash scripts/tests/review-external-instructions-docs.test.sh` が ok、`python3 -I scripts/review-context-scan --help` が終了コード 0、`TMPDIR=/dev/shm/pelway-verify-tmp-$$ mise run verify` が終了コード 0（`script-test: 73 tests ok`、244.86 秒）、`bash scripts/pr-size.sh` が `pr-size: +584 / -4` だった。
5. 改善案: `scripts/review-context-scan` に repo skill の内容 fingerprint を計算する検査を足し、Claude の digest 計算方法が分かり次第 digest 照合へ置き換える。あわせて `docs/dev-environment.md` のカナリア手順に、配置するファイル名と削除手順の例を表で整理する。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`/home/hatai/.agents/skills/receiving-code-review`（repo 外。参照はしたが、Pelway の手順の根拠にはしない）

## 実装者メモ（round 3・[文書のずれ] の nit のみ）

対象 head: 3cdb53699dbc3916ea01bf6a053891a2c9b43e71

1. 詰まった箇所: 手順 9「Approve のとき」: claude round 3 は approve だったが、`[文書のずれ]` の nit が 3 件残っていた。今回は印の nit だけを直す round で、レビューのラウンド数には数えない。codex round 3 は利用上限でレビュー前に止まっており、現在の head に必要な結果はまだそろっていない。
2. 曖昧だった文: 「見出しを「round 3 の最終」に変えるか、兄弟 HOME の項目を round 3 の節に分ける。」（PR #934 の claude round 3 レビュー）
3. 仮定と解釈: 兄弟 HOME の項目だけを分けると同じ失敗の筋の一覧を二重に書くため、節全体を round 3 の最終版とする方を選んだ。PR 本文の 2 件は本文だけを直し、`permissions.deny` の `Read(//home/hatai/...)` と `sandbox.filesystem.denyRead` の `/home/hatai/...` の違いと、確認済み bundled Claude skill を含む false positive の筋にそろえた。
4. 足りなかった情報・検証手段: 最初の verify は `TMPDIR` に指定した `/dev/shm/pelway-verify-tmp-989338` を作っていなかったため、mise が一時ファイルを作れず終了コード 1 だった。ディレクトリを作って再実行した最終確認は `TMPDIR=/dev/shm/pelway-verify-tmp-1796150184 mise run verify` → 終了コード 0（`script-test: 73 tests ok`、245.73 秒）。`bash scripts/pr-size.sh` → `pr-size: +596 / -4`。
5. 改善案: `write-pull-request` の本文更新で、実際に fixture を足した round と作業ログの節名がずれていないかを確認する一覧を足す。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`/home/hatai/.agents/skills/receiving-code-review`（repo 外。参照はしたが、Pelway の手順の根拠にはしない）

## 実装者メモ（round 3・[文書のずれ] の nit のみ・2 回目）

対象 head: b6733155236950ba515fde7a49a2e68219dced76

1. 詰まった箇所: 手順 9「Approve のとき」: claude round 3 の再レビューは approve だったが、`[文書のずれ]` の nit が 2 件残っていた。レビューのラウンド数には数えない再対応として、PR 本文の検証値を最後に検証した head の値にそろえ、repo 外 skill の記録を実際の場所に直した。
2. 曖昧だった文: 「実際に読んだ場所をそのまま書き、手順として従ったかどうかを書き添える。使っていなければ記録から外す。」（PR #934 の claude round 3 レビュー）
3. 仮定と解釈: `receiving-code-review` は `/home/hatai/.agents/skills/` にある repo 外の skill なので、参照した事実は残しつつ、Pelway の手順の根拠にはしないと明記した。PR 本文の round 経過を削る印の無い nit は、この round では直さない。
4. 足りなかった情報・検証手段: 最終確認は `TMPDIR=/dev/shm/pelway-verify-tmp-nit2 mise run verify` → 終了コード 0（`script-test: 73 tests ok`、245.47 秒）、`bash scripts/pr-size.sh` → `pr-size: +608 / -4`。
5. 改善案: 実装者メモの「使ったスキル」は repo 内 `.agents/skills/` と repo 外の参照を分けて書き、repo 外のものは手順の根拠にしない。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`/home/hatai/.agents/skills/receiving-code-review`（repo 外。参照はしたが、Pelway の手順の根拠にはしない）

## 実装者メモ（round 3・[文書のずれ] の nit のみ・3 回目）

対象 head: 9aa288509f27a3ec7fab5d633f4c19ddf4df09ab

1. 詰まった箇所: 手順 9「Approve のとき」: claude round 3 の 3 回目のレビューは approve だったが、JSON object でない行・文字列の attachment / payload・数値の content が終了コード 2 にならず、未捕捉例外で終了コード 1 になる `[文書のずれ]` の nit が残っていた。
2. 曖昧だった文: 「`jsonl()` が返す行と、`attachment`・`payload`・`content` を読む箇所で、期待する dict・list でなければ ValueError にする。」（PR #934 の claude round 3 レビュー）
3. 仮定と解釈: JSONL の各行は object、Claude の attachment は object、Codex の payload は object、payload content は list と解釈した。欠損・null はこれまでどおり空の object / list として扱い、型が違う値だけ測定不能にした。
4. 足りなかった情報・検証手段: 先に fixture を足した red では、`[]`・`attachment:"x"`・`payload:"x"`・`content:5` がいずれも traceback を出して終了コード 1 だった。修正後は `bash scripts/tests/review-context-scan.test.sh` → `review-context-scan: ok`、`python3 -I scripts/review-context-scan --help` → 終了コード 0、`TMPDIR=/dev/shm/pelway-verify-tmp-shape mise run verify` → 終了コード 0（`script-test: 73 tests ok`、246.23 秒）、`bash scripts/pr-size.sh` → `pr-size: +620 / -4`。
5. 改善案: JSONL を読む道具では、入口で各行の object 型を確かめる fixture を最初から用意し、構造の一部だけを読む変更でも malformed shape の回帰を試験する。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`/home/hatai/.agents/skills/receiving-code-review`（repo 外。参照はしたが、Pelway の手順の根拠にはしない）

## 実装者メモ（round 3・[文書のずれ] の nit のみ・4 回目）

対象 head: 6822ae23dce2e1a39260f96f0ff7879a11940772

1. 詰まった箇所: 手順 9「Approve のとき」: claude round 3 の 4 回目のレビューは approve だったが、深い入れ子の JSON が RecursionError で終了コード 1 になることと、pr-size の記録値が対象 head の値とずれている `[文書のずれ]` の nit 2 件が残っていた。実装コミットを素の `git commit` で作り、名義を `scripts/agent-gh dev git commit` で作り直す必要があった。
2. 曖昧だった文: 「コミットしてから pr-size を測り直し、メモと PR 本文の値を、名前を挙げた head の値にそろえる（今の head dd00507e なら +664 / -4）。」（PR #934 の claude round 3 レビュー）
3. 仮定と解釈: 深い入れ子は JSON として読めた場合でも object ではないため測定不能だが、CPython の再帰上限に当たる入力は JSONL として読めない入力と解釈した。pr-size は実装コミットの木で測り、後続の実装者メモ用コミットの行数は「対象 head」の値に含めない。
4. 足りなかった情報・検証手段: 深さ 3000 の配列では RecursionError にならず終了コード 2（object ではない）だったが、深さ 100000 では修正前に traceback と終了コード 1 を再現した。修正後は `bash scripts/tests/review-context-scan.test.sh` → `review-context-scan: ok`、`TMPDIR=/dev/shm/pelway-verify-tmp-recursion mise run verify` → 終了コード 0（`script-test: 73 tests ok`、252.29 秒）、実装コミット後の `bash scripts/pr-size.sh` → `pr-size: +677 / -4`。
5. 改善案: `scripts/review-context-scan` の JSONL 入口では、書式エラーと再帰上限を分けた fixture を先に用意し、実装コミット後に `scripts/pr-size.sh` を実行する順序を実装者メモの雛形へ明記する。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`/home/hatai/.agents/skills/receiving-code-review`（repo 外。参照はしたが、Pelway の手順の根拠にはしない）

## 実装者メモ（round 3・[文書のずれ] の nit のみ・5 回目）

対象 head: 6176cc4063febed52c0aae634eb171456396b1c6

1. 詰まった箇所: 手順 9「Approve のとき」: claude round 3 の 5 回目のレビューは approve だったが、作業ログの最終版が malformed fixture 5 件を挙げていないことと、PR 本文に round の履歴が残っている `[文書のずれ]` の nit 2 件が残っていた。
2. 曖昧だった文: 「本文の編集だけなので head は動かない。」（PR #934 の claude round 3 レビュー）
3. 仮定と解釈: PR 本文の「レビューと QA」と `## ラウンドの履歴` の整理は GitHub 上の本文だけを変え、head に入れるのは作業ログ側の最終版の更新だけと解釈した。round の履歴の正本は実装者メモなので、本文からは履歴を除いた。
4. 足りなかった情報・検証手段: `TMPDIR=/dev/shm/pelway-verify-tmp-nit5 mise run verify` → 終了コード 0（`script-test: 73 tests ok`、248.65 秒）、実装コミット後の `bash scripts/pr-size.sh` → `pr-size: +689 / -4`。
5. 改善案: PR 本文の更新では、見出しごとの正本（実装者メモ・round サマリー・PR 本文）を先に対応付け、同じ記録を複数の節へ書かない。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`/home/hatai/.agents/skills/receiving-code-review`（repo 外。参照はしたが、Pelway の手順の根拠にはしない）

## 実装者メモ（round 4）

対象 head: 86843fcc393eb404dffa0d012fc511c309f72bfa

1. 詰まった箇所: 手順 9: claude round 4 は `request-changes` で、専用 HOME が `/home/hatai/.claude/CLAUDE.md` と `rules/*.md` を止めるという前提が、記録上の Project instructions と cwd の祖先探索に反することが must-fix だった。外部へ送信せずに Claude の実際のモデル入力を測る方法を作る必要があった。
2. 曖昧だった文: 「Claude Code の設定で特定の CLAUDE.md を読み込みから外せるなら、それを使う。」（PR #934 の claude round 4 レビュー）
3. 仮定と解釈: worktree を `/home/hatai` の外へ移す方式は T3 の固定の置き場所を変え、`--setting-sources` は必要な repo instructions まで外すため、祖先の外部パスだけを外す `claudeMdExcludes` を選んだ。`--settings` に同じ指定を与えた事前測定は settings の効果を示すが、`~/.claude-review/settings.json` と T3 provider instance を通した実環境ではないため、適用後の確認用セッションを合格条件に残す。
4. 足りなかった情報・検証手段: API の送信先を loopback の capture server に向けた確認用セッションでは、baseline の request に 2 ファイルが 1 回ずつ入り、`claudeMdExcludes` を与えた request では 0 回だった。request は Anthropic へ送らず capture は削除した。`TMPDIR=/dev/shm/pelway-verify-tmp-r6 mise run verify` → 終了コード 0（`script-test: 73 tests ok`、246.19 秒）。実装コミット後の `bash scripts/pr-size.sh` → `pr-size: +710 / -4`。途中の `pelway-verify-tmp-claudemd` は、既存テストの偽 hasher がパス中の `-c` を `-c` オプションと誤認して失敗したため、検証用ディレクトリ名を変えて再実行した。
5. 改善案: Claude の context 読み込みを外部送信なしで確かめる loopback capture を、秘密を含む実ホームではなく専用の練習用ディレクトリで再現できる検査道具にする。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`/home/hatai/.agents/skills/receiving-code-review`（repo 外。参照はしたが、Pelway の手順の根拠にはしない）

## 実装者メモ（round 4・[文書のずれ] の nit のみ）

対象 head: 5df97ecf83b267693cb8b054d2d4aac7ea400fff

1. 詰まった箇所: 手順 9「Approve のとき」: claude round 4 は approve だったが、設定表と人間側作業への `claudeMdExcludes` の欠落、専用 HOME の効果の断定、wording pin の説明、失敗の筋の round 名の 4 件が残っていた。
2. 曖昧だった文: 「直し方: 「wording pin。文言の有無だけを確かめ、意味の確認はレビュー」と書く。手順そのものを pin したいなら、:374 にしか無い `"claudeMdExcludes": ["/home/hatai/.claude/**"]` をそのまま pin する。」（PR #934 の claude round 4 レビュー）
3. 仮定と解釈: 手順そのものを検査する構造ではなく presence check として正直に書く方を選び、pin する文言は手順で使う設定片に揃えた。専用 HOME の効果は未測定なので、祖先探索が cwd で決まることからの見込みと書いた。
4. 足りなかった情報・検証手段: `bash scripts/tests/review-external-instructions-docs.test.sh` → `review-external-instructions-docs: ok`、`bash scripts/tests/review-context-scan.test.sh` → `review-context-scan: ok`、`python3 -I scripts/review-context-scan --help` → 終了コード 0。`TMPDIR=/dev/shm/pelway-verify-tmp-r4nit mise run verify` → 終了コード 0（`script-test: 73 tests ok`、242.84 秒）。実装コミット後の `bash scripts/pr-size.sh` → `pr-size: +721 / -4`。
5. 改善案: 設定手順を変えるときは、設定表・残る人間側の作業・失敗の筋・PR 本文の 4 か所の対応付けを先に作り、wording pin の説明は presence check の文型で書く。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`/home/hatai/.agents/skills/receiving-code-review`（repo 外。参照はしたが、Pelway の手順の根拠にはしない）

## 実装者メモ（round 5）

対象 head: 6457fe4ba601a116f8128ee2baedacd352e743d5

1. 詰まった箇所: 手順 9「request-changes のとき」: GLM round 5 の must-fix は走査ではなく試験の oracle の弱さで、壊れた行・記録だけを持つ 6 件の fixture が、形の違う値を読み飛ばす回帰を見分けられなかった。あわせて作業ログの round 名と dev-environment の「外部経路」の定義の `[文書のずれ]` 2 件が残っていた。
2. 曖昧だった文: 「cwd と測定に必要な残りの記録（Claude は instructions と skill_listing、Codex は root と file ref を持つ skills_instructions）をそろえ、形の違う行・記録だけを終了コード 2 の原因にする。」（PR #934 の GLM round 5 レビュー）
3. 仮定と解釈: 実際のセッション記録に近い形として、clean になる記録を先に置き、その後ろに壊れた行・記録を 1 つだけ足す形にした。読み飛ばしの回帰なら `result=clean` に進み、正しい実装なら壊れた箇所の文言で終了コード 2 になる。「外部経路」は、置き場所で判定する指示ファイル・skill root と、置き場所によらず名前と digest で判定する skill の 2 つに分けた。round 5 の再レビューと QA は、開発リードの直接指示（濱田さんの依頼で止まっている PR を進める旨）により実装者は委託せず、開発リードが立てる。この round だけ、`implement-issue` の再レビュー委託の既定から外れる。
4. 足りなかった情報・検証手段: 6 か所の ValueError を一時的に `continue` へ変えた mutation では、6 件とも終了コード 0・`result=clean` になり、fixture が回帰を検出できることを確かめた。mutation を戻した後は `bash scripts/tests/review-context-scan.test.sh` → `review-context-scan: ok`、`bash scripts/tests/review-external-instructions-docs.test.sh` → `review-external-instructions-docs: ok`、`python3 -I scripts/review-context-scan --help` → 終了コード 0。`TMPDIR=/dev/shm/pelway-verify-tmp-r5 mise run verify` → 終了コード 0（`script-test: 73 tests ok`、373.02 秒）。実装コミット後の `bash scripts/pr-size.sh` → `pr-size: +746 / -4`。
5. 改善案: 測定不能の negative fixture は、最初から clean になる完全な記録へ壊れた要素を 1 つだけ混ぜ、終了コードだけでなく原因の文言まで確かめる雛形にする。

使ったスキル: `.agents/skills/implement-issue`、`.agents/skills/write-pull-request`、`/home/hatai/.agents/skills/receiving-code-review`（repo 外。参照はしたが、Pelway の手順の根拠にはしない）
