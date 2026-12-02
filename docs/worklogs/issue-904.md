# Issue #904 の作業ログ

## 失敗の筋（実装前）

- 失敗の筋: mise-action を使う workflow の `version:` が、HTTP 618 をリトライしない v2026.12.0 未満の版（v2026.11.5）のままになっている
  確かめ方: `bash scripts/tests/mise-pin.test.sh` が、mise-action を使う各 workflow の `version:` について失敗すること（実装前は verify・nightly・security-scan・mise-bump の 4 つが失敗、rc=1）
- 失敗の筋: `version:` を上げても `Assert mise version` ステップが旧版を検証したままで、導入ステップの直後に落ちる
  確かめ方: `bash scripts/tests/mise-pin.test.sh` の前半（`version: v2026.12.0` と `grep -q "2026\.11\.5"` の組み合わせの一時 workflow で失敗すること）と後半（リポジトリの workflow で `version:` と Assert が一致すること）
- 失敗の筋: workflow どうしで版が食い違う（片方だけ上げる）
  確かめ方: 同テストの前半（`version:` が 2 つある一時 workflow で失敗すること）と後半（各 workflow の `version:` が 1 つであること）
- なし（理由: 受け入れ条件 1（切り分け結果）は切り分けコメント https://github.com/hatai/Pelway/issues/904#issuecomment-7337310604 に残っており、コードで確かめるものではない）
- なし（理由: 受け入れ条件 2〜4 は main に入った後の nightly の run で確かめるもので、この PR の差分では確かめられない）

## 実装者メモ（round 1）

対象 head: b5af956093167cb8d917eb352a65fc8ec8e2fdf1

1. 詰まった箇所: 手順 6 の `mise run verify`: v2026.12.0 で動かすと、タスク内から呼ばれるシステム版 mise（2026.11.14 が生成した `~/.local/share/mise/command-wrappers` 経由、`/usr/bin/mise` 固定）が「not trusted」で落ちた。v2026.12.0 を起動するたびに 2026.11.14 形式の信頼エントリ（`~/.local/state/mise/trusted-configs`）が削除されるため。`MISE_TRUSTED_CONFIG_PATHS="$PWD"` で回避した。`mise install --locked` はグローバル設定（`~/.config/mise/config.toml` の python・poetry・pnpm が lockfile に無い）で落ちるため、`MISE_CONFIG_DIR` を空ディレクトリにして CI と同じ状態で確認した（18/18、exit=0）。verify は `script-test` の `.agents/skills/verify-pelway/verify-run.test.sh`（`make_run_dir`・`locks_dir_ready`）だけが失敗し、変更前の木でも同じ失敗。この sandbox では `/tmp`・`/home` の所有者が `nobody` に見え、`dir_chain_safe` の祖先の所有者検査に落ちる環境起因のため、詳細文書の「verify の失敗が自分の変更と無関係に見えるとき」に従い `PELWAY_AGENT_SKIP_VERIFY_GATE=1` で push した
2. 曖昧だった文: 「mise-bump.yml も同じ版を固定しているなら、同じ PR で揃えてください。」（Issue #904 の hatai の決定コメント）と「・github/workflows/ の変更を、hatai の許可なく push すること」（同 Issue の対象外）。決定コメントが許可を出しているので push した
3. 仮定と解釈: `docs/dev-environment.md` のmise-action の版（`v5.2.9` とそのコミット sha）は workflow と `actions.lock`（`v5.3.0`）と食い違っていたため、同じ文の行を直すついでに `v5.3.0` の sha（`924e7c58…`）に揃えた。`mise-bump.yml` の「verify.yml と同じピン」コメントも同じく `v5.2.9` のままだったので直した。`verify.yml` の「@v5.2.9 を参照する」コメントも同様。`mise.lock` は変えていない（digest は正しいと切り分け済み）
4. 足りなかった情報・検証手段: ローカルに mise v2026.12.0 を入れる経路。`scripts/agent-gh dev api` で release asset（`mise-v2026.12.0-linux-x64.tar.xz`）を取得し、API の digest（`01af8636…`）と一致を確認して `/tmp/opencode` に展開した。受け入れ条件 2〜4 は main に入った後の nightly での確認が要る
5. 改善案: `docs/dev-environment.md` の CI の節に「mise 本体は HTTP 618 をリトライする v2026.12.0 以降に固定する。`scripts/tests/mise-pin.test.sh` が workflow 間の一致を検査する」を足した（本 PR で実施）。`docs/agents/implement-issue-details.md` の「verify の失敗が自分の変更と無関係に見えるとき」に、sandbox で `/tmp`・`/home` の所有者が `nobody` に見える環境では `verify-run.test.sh` が落ちる旨を書く

使ったスキル: implement-issue

## 失敗の筋（最終）

- 失敗の筋: mise-action を使う workflow の `version:` が、HTTP 618 をリトライしない v2026.12.0 未満の版のままになっている
  確かめ方: `bash scripts/tests/mise-pin.test.sh`（実装前は 4 workflow が失敗、実装後は `PASS mise-pin`）
- 失敗の筋: `version:` を上げても `Assert mise version` ステップが旧版を検証したままで、導入ステップの直後に落ちる
  確かめ方: 同テストの前半（`version: v2026.12.0` と `grep -q "2026\.11\.5"` の一時 workflow で失敗すること）と後半（リポジトリの workflow で一致すること）
- 失敗の筋: workflow どうしで版が食い違う
  確かめ方: 同テストの前半（`version:` が 2 つある一時 workflow で失敗すること）と後半
- なし（理由: 受け入れ条件 1 は切り分けコメント https://github.com/hatai/Pelway/issues/904#issuecomment-7337310604 に結果が残っており、コードで確かめるものではない）
- なし（理由: 受け入れ条件 2〜4 は main に入った後の nightly の run で確かめるもので、この PR の差分では確かめられない）
