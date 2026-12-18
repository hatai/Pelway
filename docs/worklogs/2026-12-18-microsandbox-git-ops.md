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

1. **bind mount 上のファイルは、uid/gid 指定が無いとゲストから root 所有に見える**。これは `stat-virt` とは無関係の仮想化で、非 root のゲストプロセスは仮想化された権限上書き込めず、git は `dubious ownership` で止まる。upstream の Issue #741（closed・completed）が同じ問題を扱っている
2. **正規の解決策はマウントの `uid`/`gid` オプション**（PR superradcompany/microsandbox#1451、2026-08-24 マージ。v0.8.4 に収録）。host の所有権を変えずにゲストからの見え方だけを指定できる。`--mount-dir <src>:<dest>:...,uid=1000,gid=1000` の形
3. **rename 攻撃は拒否される**。ro で重ねたファイルは、同じディレクトリに複製を作って `mv` で置き換える攻撃（git の config 書き込みと同じ形）でも置き換えられない。現行 bwrap の config/hooks 保護は microsandbox でも再現できる
4. 動作が確認できた構成: worktree と共有 git dir に `rw,nosuid,stat-virt=relaxed,host-perms=mirror,uid=<host uid>,gid=<host gid>`、保護対象 4 箇所に `ro,nosuid,stat-virt=relaxed,host-perms=mirror` の重ね、`--security restricted`、git 操作は `su-exec` で非 root

## 残る判断材料

- relaxed ではゲストが作った symlink が host に本物の symlink として残る。ゲスト内の解決は `RESOLVE_BENEATH` で封じられるが、host 側のツール（エディター・git・ほかのエージェント）はその symlink を辿る。エージェントが共有内に host の任意パスを指す symlink を作れる点は、bwrap 現行との差分として導入判断に残る

## 片付けの状態

- `~/.microsandbox-trial` は結果の証跡として残置（3 回分の run ディレクトリ・ログ・`git-ops-summary.txt` を含む）
- 本番の `~/.microsandbox` は作られていない。隔離は維持されている
