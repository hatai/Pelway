# Renovate の GitHub Actions 更新における releaseTimestamp の調査

Issue #2053 の調査。Renovate の github-actions manager が更新する action の版について、`minimumReleaseAge` がどの時刻を版の年齢として測るかを確認した。Dependabot の github-actions の `cooldown` がどの時刻で待つかも、公式文書と dependabot-core の実装に当たった。方式の実装はこの Issue の対象外で、hatai が選んだ (1)「現状のまま受け入れて文書に明記する」を記録する。

対象は通常の version update である。Renovate の security update は `minimumReleaseAge` を通さずに出され、Dependabot の `cooldown` も version updates にだけ適用される [renovate-min-age (2027/01), 「What happens to security updates?」] [dependabot-options (2027/01), 「cooldown」]。

## 結論

- Renovate は、version らしい `owner/action@vX` の参照を github-tags datasource で更新する。軽量タグではコミットの committer 日時、annotated tag（注釈付きタグ）では tagger 日時を `releaseTimestamp` にし、同じタグ名の GitHub Release があるときは、その `publishedAt` と比べて新しい方を使う [renovate-manager-extract (2027/01), extract.ts L158-L166] [renovate-tags-query (2027/01), tags-query-adapter.ts L39-L99] [renovate-github-tags (2027/01), index.ts L79-L121]。
- このため Renovate では、古いコミットに今日付けた軽量タグは、対応する GitHub Release がなければ古いコミットの日時で判定され、7 日の待機を通る。GitHub Release を今日公開したときは、その `publishedAt` の方が新しいので待機に入る [renovate-tags-query (2027/01), tags-query-adapter.ts L39-L99] [renovate-github-tags (2027/01), index.ts L103-L115]。
- Dependabot の通常の version tag 更新では、cooldown の判定に `git for-each-ref` の `%(creatordate:iso)` を使う。GitHub Release の `published_at` は、この経路では参照していない [dependabot-latest-version-finder (2026/12), latest_version_finder.rb L195-L249] [dependabot-package-details-fetcher (2026/12), package_details_fetcher.rb L144-L184] [dependabot-git-metadata-fetcher (2026/12), git_metadata_fetcher.rb L341-L373]。
- `creatordate` は、annotated tag では tagger 日時、軽量タグでは指しているコミットの committer 日時になる。したがって Dependabot でも、古いコミットに今日付けた軽量タグは古い日時で判定され、7 日の待機を通る [git-for-each-ref (2026/06), FIELD NAMES] [git-tag (2026/06), DESCRIPTION]。
- Dependabot が更新候補を commit SHA の文字列として扱う経路では、提案 SHA そのものではなく `latest_version_tag` を基準にする。まずそのタグに対応する GitHub Release の `published_at`、次に同じタグの `creatordate`、最後に `latest_version_tag.commit_sha` の committer 日時を探す。通常の version tag 更新と同じ扱いではない [dependabot-latest-version-finder (2026/12), latest_version_finder.rb L210-L217] [dependabot-latest-version-finder (2026/12), latest_version_finder.rb L314-L399] [dependabot-latest-version-finder (2026/12), latest_version_finder.rb L405-L408]。
- hatai は 2027-01-02 に (1)「現状のまま受け入れて文書に明記する」を選んだ [pelway-issue-2053-decision (2027/01), comment]。

## 用語

`releaseTimestamp` は、Renovate が版の年齢を測るのに使う時刻である。Renovate は `minimumReleaseAge` を版ごとに適用し、時刻を持つ版が設定した期間より古くなったときだけ更新を出す [renovate-min-age (2027/01), 「What is Minimum Release Age?」] [renovate-min-age (2027/01), 「How long does Renovate wait?」]。

Git の annotated tag は tagger 名、作成日時、メッセージを持つ tag object である。軽量タグは object を指す名前だけで、通常は commit object を指す [git-tag (2026/06), DESCRIPTION]。`git for-each-ref` の `creatordate` は、commit object なら committer 日時、tag object なら tagger 日時を返す [git-for-each-ref (2026/06), FIELD NAMES]。

```
For commit and tag objects, the special `creatordate` and `creator` fields will correspond to the
appropriate date or name-email-date tuple from the `committer` or `tagger` fields depending on the
object type. These are intended for working on a mix of annotated and lightweight tags.

commit object と tag object では、特別な `creatordate` と `creator` のフィールドが、object の種類に応じて
`committer` または `tagger` の適切な日時、または名前とメールアドレスと日時の組に対応する。これらは
annotated tag と軽量タグが混ざったものを扱うためのものである。
```

[git-for-each-ref (2026/06), FIELD NAMES]

## Renovate

Renovate の github-actions manager は、version らしい参照では datasource を github-tags にする。version らしくない参照では github-digest にする [renovate-manager-extract (2027/01), extract.ts L158-L166]。この文書が扱う残る経路は、version らしいタグの更新である。

github-tags datasource は GraphQL でタグを読む。target が `Commit` なら `committedDate` を、target が `Tag` なら `tagger.date` を `releaseTimestamp` に入れる [renovate-tags-query (2027/01), tags-query-adapter.ts L39-L99]。続いて GitHub Release を読み、同じタグ名に `publishedAt` があれば、タグ側の時刻と比べて新しい方で上書きする [renovate-releases-query (2027/01), releases-query-adapter.ts L11-L32] [renovate-github-tags (2027/01), index.ts L89-L121]。

Renovate の公式文書は、digest 更新の説明で、github-tags の時刻が push 日時ではないことと、既存タグの付け替えを検知できないことを明示している。

```
Datasources whose timestamps reflect when the matched version was first released (such as
`github-tags` for digest-pinned GitHub Actions) cannot detect re-published content. If an existing
tag is force-pushed to new commits, the digest update ages against the original release date, so
it may pass Minimum Release Age immediately.

Note that this is not true when using `github-releases`, which has metadata to indicate when the
GitHub Release was created and published, whereas `github-tags` uses the `committedDate`, which
is separate from when it was pushed. GitHub no longer provides that metadata in their API.

一致した版が最初にリリースされた時刻を返す datasource（digest で固定した GitHub Actions の `github-tags` など）は、
再公開された内容を検知できない。既存のタグが新しいコミットに force push されると、digest 更新は元のリリース日時で
年齢を測るため、Minimum Release Age をすぐに通ることがある。

`github-releases` は GitHub Release が作られ公開された時刻の metadata を持つのでこの限りではないが、
`github-tags` は `committedDate` を使い、それは push された時刻とは別である。GitHub はもうその metadata を API で提供していない。
```

[renovate-min-age (2027/01), 「digest updates」]

この文書の注釈は digest 更新の節にあるが、時刻の意味は version らしいタグを読む datasource の実装とも一致する [renovate-tags-query (2027/01), tags-query-adapter.ts L39-L99]。git object には push 日時が入らないため、Renovate の設定で「タグを GitHub に push した日時」に基づく待機は書けない。書けるのは、datasource が返す `releaseTimestamp` をいつまで待つかの指定である [renovate-min-age (2027/01), 「Where does the release timestamp need to be set?」]。

## Dependabot

GitHub の公式文書は、`cooldown` が version updates にだけ適用され、新しいリリースが cooldown 期間内にある依存の更新を Dependabot が飛ばすと説明している。ただし、git tag に対して「release」の時刻をどこから取るかは書いていない [dependabot-options (2027/01), 「cooldown」]。

```
If a dependency’s new release falls within its cooldown period, Dependabot skips updating the version for that dependency.

依存の新しいリリースが cooldown 期間内にあるとき、Dependabot はその依存の版の更新を飛ばす。
```

[dependabot-options (2027/01), 「cooldown」]

dependabot-core の github-actions update checker は、`update_cooldown` を `LatestVersionFinder` に渡す [dependabot-update-checker (2026/12), update_checker.rb L166-L176]。version tag の更新候補では、`LatestVersionFinder` が `allowed_version_tags_with_release_dates` を使い、各候補が cooldown 期間内かを調べる [dependabot-latest-version-finder (2026/12), latest_version_finder.rb L195-L249]。

この `allowed_version_tags_with_release_dates` は、`fetch_tag_and_release_date` が返した日時を候補に付ける [dependabot-package-details-fetcher (2026/12), package_details_fetcher.rb L168-L184]。`fetch_tag_and_release_date` は `git_commit_checker.refs_for_tag_with_detail` の結果を使う [dependabot-package-details-fetcher (2026/12), package_details_fetcher.rb L144-L166]。その結果は、bare clone したリポジトリで `git for-each-ref --format="%(refname:short) %(creatordate:iso)" refs/tags` を実行して作られる [dependabot-git-metadata-fetcher (2026/12), git_metadata_fetcher.rb L341-L373]。

つまり、通常の version tag 更新で Dependabot が待つ時刻は `creatordate` である。annotated tag なら tagger 日時、軽量タグならコミットの committer 日時になる。古いコミットに今日付けた軽量タグは、古いコミットの日時で cooldown を通る [git-for-each-ref (2026/06), FIELD NAMES] [git-tag (2026/06), DESCRIPTION]。

例外らしき経路がある。`LatestVersionFinder` は、更新候補が commit SHA の文字列のときだけ `commit_metadata_details` を使う。ここで調べる対象は提案 SHA ではなく `latest_version_tag` で、まずそのタグに対応する GitHub Release の `published_at` を探す。Release が無ければ同じタグの `creatordate`、それも無ければ `latest_version_tag.commit_sha`（`commit_ref`）の committer 日時を使う [dependabot-latest-version-finder (2026/12), latest_version_finder.rb L210-L217] [dependabot-latest-version-finder (2026/12), latest_version_finder.rb L314-L399] [dependabot-latest-version-finder (2026/12), latest_version_finder.rb L405-L408]。共通モジュール `GitCooldownDateResolver` にも同じ優先順位が書かれている [dependabot-git-resolver (2026/12), git_cooldown_date_resolver.rb L42-L89]。ただし、通常の version tag の候補を絞る経路はこのモジュールの `resolve_candidate_date` を呼ばず、上で見た `creatordate` の一覧を使う [dependabot-latest-version-finder (2026/12), latest_version_finder.rb L220-L249] [dependabot-package-details-fetcher (2026/12), package_details_fetcher.rb L144-L184]。

cooldown 期間内かどうかの比較は秒単位で、`cooldown_days * 24 * 60 * 60` 秒に満たない候補を期間内とする [dependabot-cooldown-calculation (2026/12), cooldown_calculation.rb L29-L34]。Pelway の `.github/dependabot.yml` は github-actions に `default-days: 7` を設定している（[`.github/dependabot.yml`](../../.github/dependabot.yml)）。


## 残る経路

古いコミットに今日付けた軽量タグとは、action の maintainer かタグを push できる人が、committer 日時の古い commit を選び、その commit に version らしい軽量タグを今日付ける操作である。commit の committer 日時は `GIT_COMMITTER_DATE` で指定できる値で、GitHub が記録した push 日時ではない [git-commit (2026/06), COMMIT INFORMATION] [git-commit (2026/06), DATE FORMATS]。

| タグと Release | Renovate | Dependabot の通常の version tag 更新 |
|---|---|---|
| 古い commit に今日付けた軽量タグ。Release なし | 古い committer 日時で待機を通る | 古い committer 日時で cooldown を通る |
| 古い commit に今日付けた軽量タグ。GitHub Release を今日公開 | Release の `publishedAt` の方が新しいので待機に入る | `creatordate` の古い committer 日時で cooldown を通る |
| 今日作った annotated tag。Release なし | 今日の tagger 日時で待機に入る | 今日の tagger 日時で cooldown に入る |

この差は、Renovate だけが version らしいタグの判定で GitHub Release の `publishedAt` を `releaseTimestamp` に合成するためである [renovate-github-tags (2027/01), index.ts L89-L121]。Dependabot の通常の version tag 更新は、Release の有無に関わらず `creatordate` の一覧で候補を絞る [dependabot-package-details-fetcher (2026/12), package_details_fetcher.rb L144-L184]。

マージ後にタグを付け替える経路は別である。どちらの待機も更新候補を出すかを決める仕組みで、マージ済みの参照が後から別の commit を指すことを止めない [renovate-min-age (2027/01), 「What happens when an update is not yet passing the minimum release age checks?」] [dependabot-options (2027/01), 「cooldown」]。

## 選択肢

### (1) 現状のまま受け入れて文書に明記する

採るもの:

- Renovate の `releaseTimestamp` 基準の待機と、Dependabot の既存の cooldown をそのまま使う。committer 日時、tagger 日時、GitHub Release の公開日時が新しく記録されている通常の登録では、公開直後の版をすぐ取り込まない緩和になる。
- 更新ツールの設定だけで済み、CI に例外一覧と独自の検査を足さない。
- 残る経路を隠さず、利用者とレビュー担当が待機の意味を読めるようにする。

捨てるもの:

- 古いコミットに今日付けた軽量タグを止める保証は捨てる。Renovate では GitHub Release がある場合だけ `publishedAt` が効き、Dependabot の通常の version tag 更新では Release があっても `published_at` を見ない。
- マージ後にタグを付け替える経路への対処は捨てる。待機は公開直後の版を避けるベストエフォートで、タグの不変性の保証ではない。
- 悪意ある maintainer が committer 日時や tagger 日時を古く書いた場合への対処も捨てる。これらの日時は git object に入る値で、GitHub の push 日時ではない。

### (2) GitHub Release の `publishedAt` が 7 日以上前であることを CI で要件にする

採るもの:

- GitHub Release を作る action については、git object の日時ではなく GitHub Release の公開日時で待機を強制できる。古いコミットに今日付けたタグと Release を組み合わせる経路を、更新ツールの種類に関係なく止められる。
- 検査を PR の作者で分けなければ、Renovate の PR、Dependabot の PR、手動の更新 PR に同じ検査を適用できる。

捨てるもの:

- GitHub Release を作らない action の更新は、例外を用意しない限り止まる。例外一覧、検査、テスト、運用の説明を保守する必要がある。
- マージ後にタグを付け替える経路は止められない。検査は PR 時点の公開日時を見るので、マージ後の書き換えまでは追わない。
- GitHub Release の無い action を広く使うなら、例外の増加で検査の意味が薄れる。対象 action の分布を先に調べる必要がある。

### (3) Renovate の github-actions 更新を止めて Dependabot に寄せる

採るもの:

- 更新 PR の発生元を 1 つに減らせる。重複する PR と、ツールごとの設定のずれを減らせる。
- Dependabot 側の cooldown だけを運用すればよいように見える。

捨てるもの:

- 肝心の経路は閉じない。Dependabot の通常の version tag 更新は `creatordate` で待つため、古いコミットに今日付けた軽量タグを通す。
- Renovate 側の更新を止めることで、Renovate が GitHub Release の `publishedAt` を待機に使える利点も失う。
- PR の重複を減らすことが目的なら別の設計が要る。これは残る経路への対策にならない。

## 決定

hatai は 2027-01-02 に (1) を選んだ。

```
「#2053 は (1) 現状のまま受け入れて文書に明記する。#2044 の受け入れ条件を Renovate の releaseTimestamp 基準の 7 日待機に直し、この経路は対象外として #2051 の説明文を直して進める。#2053 に決定を記録し、担当 hatai・ready-for-agent を付けて調査文書を書く。両方の needs-human を外す」
```

[pelway-issue-2053-decision (2027/01), comment]

この決定は、待機の意味を「公開直後の版を必ず拒否する保証」ではなく、「Renovate の `releaseTimestamp`、または Dependabot の通常の version tag 更新では `creatordate` から見て新しい版を避ける緩和」として運用することを意味する。選んだ方式の実装はこの Issue の対象外である。

## 確認できなかったこと

- dependabot-core には GitHub Release を優先する共通モジュールがあるのに、通常の version tag の絞り込みがそれを使わない理由。実装のコメントと呼び出し側が食い違って見えるが、upstream の意図は確認できなかった [dependabot-git-resolver (2026/12), git_cooldown_date_resolver.rb L11-L16] [dependabot-latest-version-finder (2026/12), latest_version_finder.rb L220-L249]。
- GitHub がタグの push 日時を取得できる公開 API を用意しているか。Renovate の公式文書は、GitHub がその metadata を API で提供していないと書いている [renovate-min-age (2027/01), 「digest updates」]。

## 出典

[renovate-manager-extract, 2027/01] renovatebot. "extract.ts." renovate. https://github.com/renovatebot/renovate/blob/bae47560849cac7adfbdfde4e7d245b528e262ed/lib/modules/manager/github-actions/extract.ts#L158-L166

[renovate-tags-query, 2027/01] renovatebot. "tags-query-adapter.ts." renovate. https://github.com/renovatebot/renovate/blob/bae47560849cac7adfbdfde4e7d245b528e262ed/lib/util/github/graphql/query-adapters/tags-query-adapter.ts#L39-L99

[renovate-releases-query, 2027/01] renovatebot. "releases-query-adapter.ts." renovate. https://github.com/renovatebot/renovate/blob/bae47560849cac7adfbdfde4e7d245b528e262ed/lib/util/github/graphql/query-adapters/releases-query-adapter.ts#L11-L32

[renovate-github-tags, 2027/01] renovatebot. "index.ts." renovate. https://github.com/renovatebot/renovate/blob/bae47560849cac7adfbdfde4e7d245b528e262ed/lib/modules/datasource/github-tags/index.ts#L79-L121

[renovate-min-age, 2027/01] Mend. "Minimum Release Age." Renovate Docs. https://docs.renovatebot.com/key-concepts/minimum-release-age/

[dependabot-options, 2027/01] GitHub. "Dependabot options reference." GitHub Docs. https://docs.github.com/en/code-security/dependabot/working-with-dependabot/dependabot-options-reference#cooldown

[dependabot-update-checker, 2026/12] dependabot. "update_checker.rb." dependabot-core. https://github.com/dependabot/dependabot-core/blob/fab0c91f964bc7da6005aaefc9d69c2f670efc07/github_actions/lib/dependabot/github_actions/update_checker.rb#L166-L176

[dependabot-latest-version-finder, 2026/12] dependabot. "latest_version_finder.rb." dependabot-core. https://github.com/dependabot/dependabot-core/blob/fab0c91f964bc7da6005aaefc9d69c2f670efc07/github_actions/lib/dependabot/github_actions/update_checker/latest_version_finder.rb

[dependabot-package-details-fetcher, 2026/12] dependabot. "package_details_fetcher.rb." dependabot-core. https://github.com/dependabot/dependabot-core/blob/fab0c91f964bc7da6005aaefc9d69c2f670efc07/github_actions/lib/dependabot/github_actions/package/package_details_fetcher.rb#L144-L184

[dependabot-git-metadata-fetcher, 2026/12] dependabot. "git_metadata_fetcher.rb." dependabot-core. https://github.com/dependabot/dependabot-core/blob/fab0c91f964bc7da6005aaefc9d69c2f670efc07/common/lib/dependabot/git_metadata_fetcher.rb#L341-L373

[dependabot-git-resolver, 2026/12] dependabot. "git_cooldown_date_resolver.rb." dependabot-core. https://github.com/dependabot/dependabot-core/blob/fab0c91f964bc7da6005aaefc9d69c2f670efc07/common/lib/dependabot/git_cooldown_date_resolver.rb

[dependabot-cooldown-calculation, 2026/12] dependabot. "cooldown_calculation.rb." dependabot-core. https://github.com/dependabot/dependabot-core/blob/fab0c91f964bc7da6005aaefc9d69c2f670efc07/common/lib/dependabot/update_checkers/cooldown_calculation.rb#L29-L34

[git-tag, 2026/06] Git. "git-tag." Git documentation. https://git-scm.com/docs/git-tag

[git-for-each-ref, 2026/06] Git. "git-for-each-ref." Git documentation. https://git-scm.com/docs/git-for-each-ref

[git-commit, 2026/06] Git. "git-commit." Git documentation. https://git-scm.com/docs/git-commit

[pelway-issue-2053-decision, 2027/01] hatai. "Issue #2053 decision comment." Pelway. https://github.com/hatai/Pelway/issues/2053#issuecomment-8304710272
