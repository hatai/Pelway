# microsandbox の WSL2 実機検証（v0.8.4）

Issue #836・PR #842（`docs/research/microsandbox.md`）の「条件付きで試す」に基づく実機検証の記録。2026-12-03 に minisforum（WSL2）で実施した。検証は対話型ウィザードスクリプト（`/tmp/microsandbox-wizards/microsandbox-trial-wizard.sh`。リポジトリにはコミットしていない試験専用の使い捨てスクリプトで、リポジトリの外に置くのはワークツリー内に置くと hk の typos などの検査が対象に取り込み、ウィザードの雛形ライブラリーがその採点に合わないため）を hatai がホスト側の shell で実行する形で行った。このスレッドを動かしている実装担当の sandbox からは `/dev/kvm` が見えないため、エージェント自身は実行していない。

## 事前準備

- hatai が `sudo usermod -aG kvm hatai` を実行済み。`id -nG hatai` に `kvm` が出ることを確認した。
- 追加前に起動した shell では `id -nG` に `kvm` が出ず `/dev/kvm` の読み書きも `FAIL` だったが、`sg kvm -c '...'` では `kvm` を含み `OK` だった。`/dev/kvm` は `crw-rw---- root kvm` で存在する。
- `~/.microsandbox`・`/etc/microsandbox/managed.json` は試験前に存在しなかった。

## 試験の隔離

- 保存先は `~/.microsandbox-trial` のみ。`MSB_HOME`・`MSB_CONFIG_PATH` を試験領域に向け、`MSB_BACKEND=local` と `allowed_backends: ["local"]` を設定し、`MSB_PATH`・`MSB_LIBKRUNFW_PATH`・`MSB_AGENTD_PATH`・`MSB_PROFILE`・`MSB_API_KEY` は取り除いて実行した。
- `install.sh`・`~/.local/bin`・シェル設定・本番の資格情報には触れていない。配布物は GitHub Releases の `microsandbox-linux-x86_64.tar.gz` を `checksums.sha256`（sha256: `1061fdaf…8533c0`）で検証して手動で配置した。
- 試験後も既定の保存先 `~/.microsandbox` は作られていなかった。使ったのは試験専用のクローンと試行専用のディレクトリーで、本番の資格情報は渡していない。これらは観測した構成の範囲の確認で、VM 全体の隔離を検証したものではない。

## 結果

| 検証 | 結果 | 根拠 |
|---|---|---|
| VM 起動（restricted・uid 1000 で `id`・`uname`） | 成功 | `msb-boot-ok` / `uid=1000 gid=993` / ゲストカーネル `6.12.118`（boot-smoke.log） |
| `msb doctor` | 「Host setup is ready」。msb・libkrunfw のパスは試験領域配下 | doctor.log。reflink 非対応の警告あり（後述） |
| `msb context` | `{"kind": "local"}` | context.json |
| `msb pull alpine` | 成功（3.4s） | pull-alpine.log |
| ELF execve・default・nosuid なし（#2121） | **失敗を再現**: `sh: /mnt/busybox: Permission denied` | exec-default-no-nosuid.log |
| ELF execve・restricted・nosuid あり | **成功**（回避策が有効） | exec-restricted-nosuid.log（busybox true が exit 0） |
| 実行ビット（`host-perms=mirror`） | guest で付けた 755 が host のファイルにも反映 | `stat` で `regular file 755` |
| symlink・`stat-virt=strict`（#2063） | **再現**: guest では `link-strict -> target` と symlink に見え `test -L` も通るが、host では 0600 の通常ファイル | volume-test の `stat` で `regular file 600` |
| symlink・`stat-virt=relaxed` | **host に本物の symlink ができ、ELOOP も出ず exit-0** | `stat` で `symbolic link 777` |
| symlink・`stat-virt=off` | **検証できず**（後述のウィザードの欠陥） | symlink-off.log |
| git の `ro` overlay（(c)） | **成功**: 共有 git dir の `config`・main の `config.worktree`・追加 worktree の `worktrees/wt/config.worktree`・`hooks/` のすべてが「読める・書けない」。保護対象の sha256 は不変 | git-ro-overlay.log |

### git ro overlay の構成

試験専用の独立 clone（`git init` した seed から `git clone --no-hardlinks`）に `extensions.worktreeConfig true` を設定し、両方の worktree に `git config --worktree msb.trial true` で `config.worktree` の実体を作った。worktree と共有 git dir をホストと同じ絶対パスで `rw,nosuid,stat-virt=strict,host-perms=mirror` としてマウントし、保護対象の 4 箇所だけ同じパスに `ro` の `--mount-file`・`--mount-dir` を重ねた。ゲスト内では `cat` で読め、`printf` の追記・作成はすべて拒否された。入れ子のマウントと `ro` の重ね合わせは v0.8.4 で機能する。

## 新しく分かったこと

1. **`stat-virt=relaxed` は v0.8.4 で実用の挙動を示した**。Issue #2063 の報告（v0.7.14）では strict が通常ファイル化・off だけが本物の symlink（ただし `ls` に ELOOP）だったが、今回 relaxed で host に本物の symlink（777）ができ、guest 内の `ls`・`test -L` も正常で ELOOP は出なかった。共有リポジトリで symlink を扱うなら relaxed が候補になる。ただし host 側に本物の symlink ができる以上、guest が共有ディレクトリー内に host の任意パスを指す symlink を作れる点は変わらない。guest 側の解決は `RESOLVE_BENEATH` で封じられても、host 側のツール（エディター・`git`・スクリプト）はその symlink を辿る。
2. **`stat-virt=off` と `host-perms=mirror` は v0.8.4 で併用できない**（`invalid config: stat_virtualization=Off cannot be combined with host_permissions=Mirror`）。off には overlay がなく chmod が host inode に直接効くため mirror が no-op になる、という upstream のエラーメッセージ。
3. **reflink が使えない**。MSB_HOME のファイルシステムでは reflink clone が作れず、`clone=auto` は独立した sparse copy になる。flat root の作成がやや遅く、ディスク使用量も増える（doctor の警告）。試験領域は合計で約 210MB になった（主にイメージキャッシュ）。
4. ゲストカーネルは `6.12.118` で、x86-64-v3 問題（#2127）の心配があった CPU でも起動した。

## ウィザードの欠陥

- `stat-virt=off` の検証は、`host-perms=mirror` との併用を v0.8.4 が拒否するため成立していなかった（上の 2）。off 単体の挙動（Issue #2063 の ELOOP）は未検証のまま。relaxed が使える以上 off を使う必要性は低いと判断し、ウィザードの修正はしていない。
- ウィザードは `sg kvm -c` で実行されたため、試験領域のファイルのグループは `kvm`（gid 993）系になっている。試験だけの領域なので実害はないが、ファイルを持ち越す場合は注意。

## 解釈

- 採否の条件だった (a) 起動・(b) の ELF 回避策・(c) git 保護の再現はクリアした。#2121 は試行した v0.8.4 では未修正だが、`--security restricted`（user mount に `nosuid,nodev` を強制）を前提にする限り実害は回避できる。なお修正 PR #2125 は 2026-12-03 にマージされ v0.8.5（2026-12-11）に収録された（この記録の後の確認。v0.8.5 の WSL2 での実測はしていない）。
- 残る阻害要因は symlink の strict での typechange（#2063）。relaxed は回避策になりうるが、host 側に symlink が現れる性質を受け入れるかの判断が要る。
- 残りの検証は (d) ネットワーク、(e) git 操作と `agent-gh`、(f) `msb exec --stream` での stdio 中継、(g) `mise run verify`。加えて statfs の性能（#1701）と secret のプレースホルダー（#2014）、#1551 の反映遅延。

## 片付けの状態

- `~/.microsandbox-trial`（約 210MB）は結果の証跡として残置。削除は `rm -rf ~/.microsandbox-trial`（ホスト側）。
- `kvm` グループからの除去は行っていない（継続して検証するため）。
