# Issue #1104 の作業ログ

## 失敗の筋（実装前）
- 失敗の筋: 生成先ディレクトリの pin を canonical パスで照合しないため、検査中に親ディレクトリが入れ替わると生成先以外のファイルを消したり上書きしたりする。確かめ方: `scripts/tests/contract-typegen.test.sh` の生成コマンドの guard 試験と、拒否時の stderr の照合。
- 失敗の筋: 比較器が `generated` 自体の symlink を拒否しないため、リンク先を committed generated と誤って比較する。確かめ方: `scripts/tests/contract-typegen.test.sh` の symlinked generated root の試験と stderr の `is a symlink` の照合。
- 失敗の筋: fmt の pin が無く、生成先とは別の基準で `bun fmt` が掛かって生成物の整形がずれる。確かめ方: `scripts/contract-typegen` の差分で `(cd "$out" && bun fmt . >/dev/null)` になっていること。

## 実装者メモ（round 1）

対象 head: 39e28de9b（この round の実装の実体を含むコミット。このメモを含むコミットの親。署名付け替え後の SHA）
1. 詰まった箇所: 手順 6: 既定の `/tmp` では `.agents/skills/verify-pelway/verify-run.test.sh` が 6 件失敗し、同じ試験は `TMPDIR=/dev/shm/pelway-1104-tmp` で通った。`scripts/agent-gh` の許可リストに `cherry-pick` が無いため、`git cherry-pick --no-commit` で適用し、コミットは `scripts/agent-gh dev git commit` で作る。
2. 曖昧だった文: 「git の commit と push は `scripts/agent-gh dev git ...` で行う」（`.agents/skills/implement-issue/SKILL.md`「決まり（毎回守る）」）
3. 仮定と解釈: `cherry-pick --no-commit` で同じ内容を適用して App 名義のコミットにすることは、Issue の「`337e21ca` の cherry-pick か同じ内容の再適用」を満たすと解釈した。本体 checkout が main 以外のブランチだったため、`agent-team.toml` は GitHub の main の版を使い、`agent-team-config` は origin/main と同じ本体 checkout の版を使う。
4. 足りなかった情報・検証手段: 親ディレクトリの差し替え競合そのものを deterministic に起こす試験は無い。`scripts/red-check origin/main --keep scripts/tests/contract-typegen.test.sh -- bash scripts/tests/contract-typegen.test.sh` は symlinked generated root の 2 件で red、現在の木では `contract-typegen.test.sh: ok`。`mise run mutants:diff` は 4 件とも missed だが、cargo の試験はこの bin を実行せず、guard は shell の `contract-typegen.test.sh` 側で見ているため cargo-mutants の検査面に乗らないと判断した。
5. 改善案: `docs/agents/implement-issue-details.md`の「手順 6 の詳細」に「cherry-pick を取り込むときは `--no-commit` で適用し、コミットは `scripts/agent-gh dev git commit` で作る」を足す。

使ったスキル: implement-issue, write-pull-request, mutation-testing

## 失敗の筋（最終）
- 失敗の筋: 生成先ディレクトリの実体が要求した canonical パスとずれるとき、生成コマンドが書き込み先を誤る。確かめ方: `crates/pelway-contract/src/bin/export-contract-types.rs` の `enter_output_dir` における `fs::canonicalize(".")` と `out_dir` の照合、および `bash scripts/tests/contract-typegen.test.sh` の生成コマンド guard 試験。
- 失敗の筋: `generated` 自体が symlink のとき、比較器がリンク先を committed generated と比較する。確かめ方: `scripts/contract-generated-diff` の `[[ -L "$dir" ]]` による拒否と、`bash scripts/tests/contract-typegen.test.sh` の symlinked generated root 試験（stderr に `is a symlink`）。
- 失敗の筋: fmt を生成先に pin しないと、別の基準で整形が掛かり生成物がずれる。確かめ方: `scripts/contract-typegen` が `(cd "$out" && bun fmt . >/dev/null)` であること。
- 失敗の筋: canonical でない `--out-dir`（`.` や `..` を含む形など）を拒否し、生成が安全側に止まる。確かめ方: `enter_output_dir` が canonical パス一致だけを通すこと。`scripts/contract-typegen` は `git rev-parse --show-toplevel` 起点の canonical パスを渡す。
