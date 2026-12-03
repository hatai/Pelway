# Trunk Merge Queue への切替手順

Kodiak から Trunk Merge Queue へマージキューを切り替えるときの手順。切替が完了するまでマージ実行者は Kodiak のまま 1 つに保ち、同じ PR を Kodiak と Trunk の両方に入れない。

## リポジトリ側の状態

- `.trunk/trunk.yaml` は `merge.required_statuses` に `mise run verify` だけを指定する。`pr-size` は PR ごとの必須チェックで済んでいるため、キューのテストでは待たない。
- `.github/workflows/verify.yml` は `main` への push、`main` 向けの pull request、`workflow_dispatch` に加えて、`trunk-merge/**` への push でも動く。
- `trunk-merge/**` への push では、`pr-size` ジョブは pull request 専用のため実行されず、octocov の coverage ジョブも実行されない。品質ゲートの `mise run verify` だけを Trunk が待つ。
- `.github/workflows/notify-grokbot.yml` は、head ブランチが `trunk-merge/` で始まる run と `trunk-io[bot]` が起こした run を Grok Bot へ通知しない。キューの内部実行を PR の出来事として扱わないためである。
- `.kodiak.toml`、`automerge` ラベルの運用、指揮役の手順、スクリプト、テストはこの段階では変えない。

公式文書:

- Merge Queue: https://docs.trunk.io/merge-queue
- キューの作成: https://docs.trunk.io/merge-queue/getting-started/install-and-create-your-queue.md
- ブランチ保護: https://docs.trunk.io/merge-queue/getting-started/configure-branch-protection.md
- CI の status check: https://docs.trunk.io/merge-queue/getting-started/configure-ci-status-checks.md
- 設定の確認: https://docs.trunk.io/merge-queue/getting-started/test-your-setup.md
- 詳細設定: https://docs.trunk.io/merge-queue/administration/advanced-settings.md
- キューの操作: https://docs.trunk.io/merge-queue/using-the-queue/reference.md
- Direct to queue: https://docs.trunk.io/merge-queue/using-the-queue/direct-to-queue.md

## 切替の順番

1. **リポジトリ側の準備を main に入れる**。`.trunk/trunk.yaml`、`trunk-merge/**` への push に対応した `verify.yml`、この手順書を入れる。マージ実行者は Kodiak のままである。
   - 戻し方: 手順 2 以降に進んでいなければ、この変更を revert する。Trunk 側の設定だけが残っても、PR を投入しなければマージ実行者は Kodiak のままである。
2. **hatai の手作業 A を行う**。Trunk のアカウントと組織、GitHub App、キューを作る。この時点では PR を 1 本も投入しない。
   - 戻し方: キューを削除するか、GitHub App をアンインストールする。ブランチ保護をまだ変えていなければ、リポジトリのマージの流れは変わらない。
3. **hatai の手作業 B を行う**。ブランチ保護を Trunk に合わせる。変更しているあいだと、変更後に動作確認が終わるまでは、`automerge` ラベルを新しく付けず、付いている PR からは外す。Classic の「Require branches to be up to date before merging」をオフにすると、Kodiak が前提にしている最新化の安全装置が効かなくなるためである。
   - 戻し方: Classic の「Require branches to be up to date before merging」をオンに戻し、push 制限や bypass から `trunk-io` を外す。Rulesets に移した場合は、移行前の Classic のルールを残しているあいだは Rulesets を無効化または削除して Classic に戻す。`automerge` の付与を再開するのは、Kodiak 側の確認が済んでからにする。
4. **動作確認を行う**。テスト用の小さな PR を `/trunk merge` で投入し、Trunk が `main` にマージするところまで確かめる。
   - 戻し方: 失敗したときは `/trunk cancel` でキューの対象を取り消し、手順 3 の戻し方を行う。テスト用 PR がマージ済みのときは、その変更だけを revert する。Kodiak の運用を止めていなければ、手順 1〜2 の状態に戻る。
5. **Kodiak の廃止を別 Issue で行う**。`.kodiak.toml` の削除、手順書・skill・スクリプト・テストの書き換えは、動作確認に合格したあとの別 Issue で行う。その Issue では差分が大きいため分割案を先に出す。
   - 戻し方: その Issue の PR がマージされる前なら PR を閉じる。マージされた後なら、Kodiak の GitHub App がまだインストールされているあいだは復旧用の PR で `.kodiak.toml` と運用を戻す。
6. **Kodiak の GitHub App をアンインストールする**。Kodiak の廃止が main に入ったあと、hatai が GitHub 側で行う。
   - 戻し方: Kodiak の GitHub App を再インストールし、復旧用の PR で `.kodiak.toml` と運用を戻す。

## hatai の手作業

### A. Trunk 側の用意

1. https://app.trunk.io/login にサインインする。
2. Merge Queue タブから **Create New Queue** を選ぶ。初回は組織の作成が先に求められる。
3. GitHub App は **Install GitHub App** から Trunk の Web アプリ経由でインストールする。GitHub 側から直接インストールした場合は、一度アンインストールして Trunk 側から入れ直す。
4. 対象リポジトリに `hatai/Pelway`、ターゲットブランチに `main` を選ぶ。GitHub の組織管理者の権限が必要である。

### B. ブランチ保護

公式文書は Rulesets を推奨している。現在の `main` は Classic のブランチ保護と、削除・非 fast-forward を禁じるルールセットを使っている。

**Classic のまま使う場合**:

1. 「Require branches to be up to date before merging」をオフにする。
2. `trunk-io` を push 制限の許可アクターに追加する。
3. `trunk-temp/**/*` と `trunk-merge/**/*` に当たるワイルドカードのルールがあれば、`trunk-io` を bypass に入れる。

**Rulesets に移す場合**:

1. Ruleset #1 を作る。対象は `main` だけ、Restrict updates を有効にし、Bypass list に `trunk-io` を **Exempt** で追加する。
2. Ruleset #2 を作る。対象は `main` だけ、Require a pull request before merging と Require status checks to pass を有効にする。`trunk-io` は bypass に入れない。
3. 2 つのルールセットを保存して動作を確かめるまで、Classic のルールは消さない。

**どちらの場合でも**:

- 組織やリポジトリのほかの Branch ruleset が `trunk-temp/**/*` または `trunk-merge/**/*` に当たるなら、Exclude by pattern で両方を除外する。末尾の `/*` まで必要である。

### C. Merge Queue の設定

1. Merge Queue → `hatai/Pelway` → **Settings** を開く。
2. **Draft PR Creation** をオフにする。これで Push-Triggered モードになり、Trunk は `trunk-merge/**` ブランチを push して CI を起動する。
3. General の **Default merge method** を **Merge Commit** にする。Kodiak と同じマージ方式に合わせる。
4. **Label Commands** を使う場合は、投入用のラベル名を `automerge` とは別の名前にする。`automerge` は切替の並行期間には使わない。

### D. 管理者の例外マージ

管理者の例外マージを Trunk のキュー経由にするかは hatai が決める。使う場合は **Trunk Sudo** GitHub App と `/trunk merge --direct` を使う（https://docs.trunk.io/merge-queue/using-the-queue/direct-to-queue.md ）。使わない場合は、これまでどおり GitHub の画面で直接マージする。公式文書ではこの経路は Emergency bypass と呼ばれ、直接マージによってキューに残っている PR のテストがやり直しになりうる。

### E. Kodiak の GitHub App

Kodiak の廃止が main に入ったあと、Kodiak の GitHub App をアンインストールする。アンインストールは「切替の順番」の手順 6 に当たる。Trunk の動作確認が終わるまではアンインストールしない。

## 動作確認

テスト用の PR は docs だけの小さな変更にする。確認の記録は PR 本文か Issue に残し、失敗した項目ごとに切替を戻したかどうかを書く。

1. Merge Queue の **Settings** で **Draft PR Creation** がオフ、**Default merge method** が **Merge Commit** になっていることを確かめる。
2. テスト用 PR を作り、hatai が `/trunk merge` をコメントしてキューに入れる。
3. Trunk が `trunk-merge/**` ブランチを push し、GitHub Actions で `verify` workflow が動くことを確かめる。run のブランチが `trunk-merge/` で始まり、ジョブ `mise run verify` が成功することを見る。
4. 同じ run で `pr-size` と `octocov (coverage diff)` が失敗せず、実行されないことを確かめる。`static (hk / fnox / pitchfork)`、`lint (fmt / clippy)`、`test (cargo test)` は実行される。
5. `notify-grokbot` workflow が走った場合は、ログに `trunk-merge` のブランチまたは `trunk-io[bot]` を理由にした skip の notice が出て、Grok Bot へ送信していないことを確かめる。
6. `pelway-dev[bot]` 名義のコメントまたはラベル付与で、テスト用 PR を Trunk のキューに入れられるかを確かめる。使う投入方法は、手作業 C で設定したラベルか `/trunk merge` コメントである。受け付けない場合は、結果を記録して手順 5 の別 Issue で代替方法を決める。
7. `needs-human` を付けた PR をキューに入れて、Trunk がどう扱うかを確かめる。投入を拒否するか、Queued のまま進まないか、進んでしまうかを記録する。投入後に `needs-human` を付けた場合は `/trunk cancel` で取り消せることも確かめる。切替後の運用が決まるまでは、`needs-human` の付いた PR をキューに入れない。
8. テスト用 PR が Trunk によって `main` にマージされることを確かめる。マージコミットの形が **Merge Commit** の設定と一致しているかも見る。
9. 失敗したときは `/trunk cancel` で取り消し、「切替の順番」の手順 3 の戻し方でブランチ保護を戻す。

## 未決事項

- `needs-human` が付いた PR の扱い: Trunk に Kodiak の `blacklist_labels` に相当する設定は見つかっていない。動作確認の結果を見て、指揮役が「`needs-human` が付いていない PR だけを投入する」か「投入後に付いたら `/trunk cancel` する」かを決める。
- `pelway-dev[bot]` 名義での投入: 動作確認で受け付けられない場合は、hatai 名義のコメントか API を使うかを別 Issue で決める。
- Trunk が投入用ラベルを外す動作と、指揮役が `automerge` の付け外しを検査する仕組みの整合: Kodiak 廃止の別 Issueで扱う。
