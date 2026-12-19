# microsandbox の git 操作検証（v0.8.4・第 2 段）

`docs/research/microsandbox.md` の検証 (e) のうち、資格情報を伴わない git 操作部分の実機検証の記録。2026-12-18 に minisforum（WSL2）で実施した。第 1 段（起動・ELF 実行・ro overlay）は `docs/worklogs/2026-12-03-microsandbox-wsl2-trial.md` に記録済み。検証は対話型ウィザードスクリプトを hatai がホスト側の shell で `sg kvm -c` 経由で実行する形で行い、エージェント自身は実行していない（実装担当の sandbox からは `/dev/kvm` が見えないため）。

## ウィザードの置き場所

ウィザードはリポジトリにコミットしない（hk の typos などの検査が対象に取り込み、ウィザードの雛形ライブラリーがその採点に合わないため。`docs/worklogs/2026-12-03-microsandbox-wsl2-trial.md` と同じ決定）。紛失（`/tmp` の掃除で 2 回消失）への対策として、内容は git オブジェクトストアの `refs/scratch/microsandbox-wizards`（push 対象外の scratch ref）に退避してあり、実行ファイルは worktree の `wizards/microsandbox-git-ops-wizard.sh` に置いた。復元は `git show refs/scratch/microsandbox-wizards:microsandbox-git-ops-wizard.sh`。

## 検証の構成

試験専用の独立 clone（`git init` した seed から `git clone --no-hardlinks`）に `extensions.worktreeConfig true` を設定し、worktree を 1 つ追加。seed には symlink（`committed-link`）と実行ビット付きファイルを入れた。マウントは第 1 段と同じ重ね方で、worktree と共有 git dir をホストと同じ絶対パスに rw、共有 `config`・両方の `config.worktree`・`hooks/` に ro を重ねた。ゲスト内では `apk` で git・su-exec を入れ（apk は root が要る）、git 操作は `su-exec` でホストと同じ uid:gid に下げて実行した。書き込み攻撃は直接の追記に加えて、git が実際に config を書くときの形（同じディレクトリに複製を作って `mv` で置き換える）の rename 攻撃を再現した。

## 3 回の実行と結果

### 1 回目（`stat-virt=strict`、uid/gid 指定なし）

- 保護テスト: 8 件すべて deny（書き込み 4・rename 4）。hash 不変、汚染なし
- git 操作: **失敗**。ゲスト内で共有の全ファイルが `root:root` に見え、uid 1000 のプロセスはファイル作成すら拒否（`can't create guest-new.txt: Permission denied`）。git は所有者不一致で `dubious ownership` を返した

### 2 回目（`stat-virt=relaxed`、uid/gid 指定なし）

- 保護テスト: 8 件すべて deny（変わらず）
- git 操作: **1 回目と同じ失敗**。`stat-virt` は symlink の表現の制御で、所有権の仮想化とは無関係と判明

### 3 回目（`stat-virt=relaxed` + rw マウントに `uid=<host uid>,gid=<host gid>`）

すべて通った。

| 検証 | 結果 | 根拠 |
|---|---|---|
| 保護テスト（書き込み 4 + rename 4） | すべて deny。uid/gid を正しく見せても ro overlay は host 側で強制される | git-ops-protection.log |
| 保護対象の hash | 不変 | `sha256sum -c` で 3 件 OK |
| 通常ファイルの commit | 成功（uid=1000・非 root） | `add-ok` / `commit-ok`（git-ops-guest.log） |
| symlink の作成と commit | 成功。index では 120000 | `symlink-create-ok` / `symlink-add-ok` / `symlink-commit-ok` |
| worktree の `.git` ポインタ解決 | 正常（同じ絶対パスでマウントしたため） | `git rev-parse --git-dir` / `--git-common-dir` |
| ゲストの commit の host 側での可視性 | 見える（`guest commit` / `guest symlink`） | host の `git log` |
| host 側の typechange 汚染 | なし（status は untracked の guest-ops.sh のみ） | host の `git status --porcelain` |
| root 所有のファイル | なし（su-exec の降格が有効） | `find -user root` が空 |
| ゲストが作った symlink の host 側の実体 | 本物の symlink（hatai 所有。relaxed の仕様どおり） | `stat` で `symbolic link 777` |

## 新しく分かったこと

1. **今回の構成（alpine ゲストで git 操作を `su-exec` で uid=1000 に降格）では、uid/gid 指定の無い bind mount のファイルはゲストから root 所有に見えた**。v0.8.4 の既定の写像は、host で microsandbox を実行したユーザーが所有するファイルを sandbox のゲストユーザー（alpine では root）の ID に対応させ、それ以外の所有者を overflow identity（nobody）に写像する。host のファイルは hatai 所有でゲストユーザーは root だったため root 所有に見え、降格後の非 root プロセスは写像後の権限上書き込めず、git は `dubious ownership` で止まった。これは `stat-virt` の strict/relaxed とは無関係の写像で、upstream の Issue #741（closed・completed）が同じ問題を扱っている。なおファイルごとの永続 override はこの fallback より優先される（v0.8.4 の `crates/filesystem/lib/backends/shared/stat_override.rs` の `BindIdentityMap`）。ゲストユーザーを起動時に変える構成では見え方が変わりうるが、今回は検証していない
2. **今回の構成での解決策はマウントの `uid`/`gid` オプション**（PR superradcompany/microsandbox#1451、2026-08-24 マージ。v0.8.4 に収録）。host の所有権を変えずに、永続 override の無いファイル全体のゲストからの見え方（fallback）を指定できる。`--mount-dir <src>:<dest>:...,uid=1000,gid=1000` の形
3. **rename 攻撃は拒否される**。ro で重ねたファイルは、同じディレクトリに複製を作って `mv` で置き換える攻撃（git の config 書き込みと同じ形）でも置き換えられない。現行 bwrap の config/hooks 保護は microsandbox でも再現できる
4. 動作が確認できた構成: worktree と共有 git dir に `rw,nosuid,stat-virt=relaxed,host-perms=mirror,uid=<host uid>,gid=<host gid>`、保護対象 4 箇所に `ro,nosuid,stat-virt=relaxed,host-perms=mirror` の重ね、`--security restricted`、git 操作は `su-exec` で非 root

## 残る判断材料

- relaxed ではゲストが作った symlink が host に本物の symlink として残る。ゲスト内の解決は `RESOLVE_BENEATH` で封じられるが、host 側のツール（エディター・git・ほかのエージェント）はその symlink を辿る。ただしこの露出は bwrap 現行と同じである: 現行の `scripts/agent-sandbox/sandbox-shell` もセッションの worktree と共有 git dir を host に書き込み可で bind しており、bwrap 内で作られた worktree 内の symlink は host にも実 symlink として残る。`scripts/agent-sandbox/opencode-plugin` の実体パス検査は同プラグイン経由のファイル操作にだけ適用され、shell 経由の symlink 作成や host 側のツール一般を制限しない。strict と relaxed の違いとしては、strict はゲストの symlink を host では通常ファイルに仮想化する（typechange 汚染と引き換えに host 側に symlink を残さない、現行 bwrap より強い面）のに対し、relaxed はその仮想化を失って bwrap 現行と同じ host 側の symlink の露出に近づく、という関係である。導入判断に残るのは「bwrap 現行と同等の露出を保つ（relaxed。typechange は起きない）」か「typechange 汚染を受け入れて host に symlink を残さない（strict）」かの選択である。host 側で共有ファイルを扱う条件はどちらを選んでも変わらず、共有内の symlink を host 側のツールが辿りうること（worktree 外を指す symlink を host のエディター・git・ほかのエージェントが辿る）は現行 bwrap と同じ前提として扱う必要がある

## 片付けの状態

- `~/.microsandbox-trial` は結果の証跡として残置（3 回分の run ディレクトリ・ログ・`git-ops-summary.txt` を含む）
- 観測した範囲での隔離の確認: 既定の保存先 `~/.microsandbox` は作られていない。使ったのは試験専用の独立クローンと試行専用のディレクトリーで、本番の資格情報（`~/.config/pelway-agent`・`~/.config/fnox`）は VM に渡していない。これらは観測した構成の範囲の確認で、VM 全体の隔離を検証したものではない
