# verify ワークフローの script-test 分割の調査

`verify` ワークフローの `test (cargo test)` ジョブの所要時間を、Checklane（CI の実行環境）の run の記録とジョブのログから測る。短縮の対象は `script-test`（`scripts/script-test.sh` が集めて実行するシェルスクリプトのテスト）を複数ジョブに分けることだけであり、`cargo test` の系列、ローカルの `mise run verify`、`nightly.yml` は範囲外である。`cargo test` の系列は `mise.toml` の `test` タスク（ビルド、nextest によるテスト、`pelway-gateway` の all-features のテスト、doctest）を指す。シャードは分割したテストの塊と、それを走らせるジョブの両方を指す。対象のコードは main のコミット `b0ea5724d`、CI の測定は 2026-12-12 の Checklane 上の run、ローカルの測定は 2026-12-13 である。

## 結論

「論点」は確認した事項、「確認結果」は本調査の結論、「根拠の強さ」は結論を支える証拠の種類を表す。

| 論点 | 確認結果 | 根拠の強さ |
|---|---|---|
| `test` ジョブの律速 | `script-test` である。速い run ではジョブ 295 秒のうち `script-test` が 261 秒で、`cargo test` の系列（126 秒）は同じジョブ内で並列に走る | 実測（ジョブのログ） |
| `script-test` の構造 | 101 ファイルを for ループで 1 個ずつ直列に実行する。遅い 8 ファイルで 163 秒（全体の 62%） | コードと実測 |
| 分割数 | 3 分割なら最も遅いシャードは 118〜124 秒で、`cargo test` のジョブ（速い run で約 160 秒）が律速になる。2 分割だと 139〜179 秒で、`cargo test` のジョブと互角かそれ以上になる | 実測値からの計算 |
| 割り方 | バイト順に並べた一覧を上から交互に割る方法（名前順交互）で、時間を均等に割った理想との差は速い run で 2 分割のとき 8 秒、3 分割のとき 31 秒である。ファイルサイズ順に並べる方法（git/git のやり方）との差は組み合わせによって 0〜46 秒で、どちらが短いかは run と分割数で変わる | 実測値からの計算 |
| GitHub Actions の matrix で生成したジョブの集約 | 公式ドキュメントの `needs.<job_id>.result` の説明には、matrix の各ジョブの結果を 1 つにまとめる規則が書かれていない | 公式ドキュメントに記載が無いことの確認 |
| cargo でビルドする `script-test` のファイル | 1 ファイル（`scripts/tests/contract-typegen.test.sh`）である。依存 36 クレートを空からビルドする時間はローカルの 2 コアで 9.8 秒である | コードとローカルの実測（CI では未測定） |

## 測定

### 測定条件

2 つの run を取り上げる。どちらも `test (cargo test)` ジョブを Checklane の 4 vCPU のランナーで実行した。検査内容は同じで、ジョブの所要時間には 1.6 倍の差がある [Checklane (2026/12), 速い run と遅い run のジョブ]。

| 呼び方 | イベントとブランチ | コミット | ジョブの所要時間 |
|---|---|---|---|
| 速い run | `main` への push | `98a86836196b2e39e2bd66e0d30dc0633d865067` | 295 秒 |
| 遅い run | Pull Request（`agent/1030-replay-eval-record`） | `c795008e59d0a31794568af2f01fdc5a4e4d8b1b`（PR の head） | 468 秒 |

同じ内容の `test` ジョブは、2026-12-12 の 06:26 から 10:20 UTC までの 9 実行で 282〜468 秒に開いた。同じ日の直近 20 run のうち検査ジョブが動いた 7 run は workflow 全体で 305〜499 秒、`lint` ジョブは 65〜153 秒、`static` ジョブは 30〜57 秒である [Checklane (2026/12), verify ワークフローの run 一覧]。

### ジョブの内訳（速い run）

ジョブのログのステップごとの所要時間である。

| ステップ | 秒 | 内訳 |
|---|---|---|
| 前 11 ステップ（checkout から `mise run fetch` まで） | 26 | mise の導入 10 秒、ビルド成果物のキャッシュの復元 8 秒、apt 3 秒、checkout 2 秒、レジストリのキャッシュの復元 2 秒 |
| `Verify (mise run verify-test)` | 261 | 下の 2 つのタスクが並列に走る |
| 後の 6 ステップ（Trunk への結果のアップロードなど） | 5 | アップロード 4 秒 |

`Verify` ステップの中の 2 つのタスクは、mise が報告した所要時間で `script-test` が 261.40 秒、`test` が 126.50 秒である。ログでは両方の出力がジョブ開始から 26 秒の時点から交錯している [Checklane (2026/12), 速い run の `Verify` ステップのログ]。

| タスク | 秒 | 内訳 |
|---|---|---|
| `script-test` | 261 | 101 ファイルを直列に実行 |
| `test` | 126 | 1 回目のビルド 58 秒、nextest の実行 52 秒（782 テスト、77 バイナリ）、`pelway-gateway` の all-features のビルドと実行 14 秒、doctest 2 秒 |

遅い run では `script-test` が 420.57 秒、`test` が 210.98 秒（1 回目のビルド 1 分 53 秒、nextest の実行 65 秒）である [Checklane (2026/12), 遅い run の `Verify` ステップのログ]。

### script-test の内訳

`scripts/script-test.sh` は `scripts/tests/*.test.sh`（97 ファイル）、`.agents/skills/*/*.test.sh`（3 ファイル）、`scripts/demo-check/selftest.sh`（1 ファイル）をバイト順に並べて for ループで 1 個ずつ実行する [Pelway (2026/12), scripts/script-test.sh]。

所要時間が長い 8 ファイルは次のとおりである。秒数はログのタイムスタンプの差（1 秒単位）で、速い run と遅い run の 2 列を示す。

| ファイル | 秒（速い run） | 秒（遅い run） |
|---|---|---|
| `scripts/tests/conductor-watch-ensure.test.sh` | 40 | 56 |
| `scripts/tests/shellcheck.test.sh` | 30 | 49 |
| `scripts/tests/conductor-watch-decision.test.sh` | 20 | 46 |
| `scripts/demo-check/selftest.sh` | 17 | 28 |
| `scripts/tests/agent-gh-verify-gate.test.sh` | 16 | 21 |
| `scripts/tests/agent-gh.test.sh` | 14 | 36 |
| `scripts/tests/mise-pin.test.sh` | 14 | 23 |
| `scripts/tests/conductor-watch-stall.test.sh` | 12 | 15 |
| 合計（全体に占める割合） | 163（62%） | 274（66%） |

### 分割の比較

各ファイルの所要時間を上記のタイムスタンプの差とし、4 通りの割り方でシャードごとの合計を計算し、最も遅いシャードの秒数を比べた。割り方は次の 4 つである。

- 名前順交互: バイト順の一覧を上から順にシャードへ交互に割る。
- サイズ順交互: ファイルのバイト数の降順に並べてから交互に割る（git/git の `slice-tests` と同じ並び）。
- 連続: バイト順の一覧を前から等分に切り分ける。
- 理想: 所要時間を知ったうえで、遅い順に最も軽いシャードへ入れる。実際には使えない比較の基準である。

最も遅いシャードの秒数を、分割数とコールドビルドの有無ごとに示す。コールドビルドとは、cargo のキャッシュを復元しないシャードで `scripts/tests/contract-typegen.test.sh` が毎回行うビルドであり、CI では未測定のため 0 秒、20 秒、40 秒の 3 通りを仮定した。

速い run（`script-test` の合計 261 秒）:

| コールドビルド | 分割数 | 名前順交互 | サイズ順交互 | 連続 | 理想 |
|---|---|---|---|---|---|
| なし | 2 | 139 | 146 | 203 | 131 |
| なし | 3 | 118 | 125 | 155 | 87 |
| なし | 4 | 95 | 95 | 128 | 66 |
| 20 秒 | 2 | 159 | 146 | 223 | 141 |
| 20 秒 | 3 | 118 | 145 | 155 | 94 |
| 20 秒 | 4 | 95 | 95 | 148 | 71 |
| 40 秒 | 2 | 179 | 155 | 243 | 151 |
| 40 秒 | 3 | 124 | 165 | 155 | 101 |
| 40 秒 | 4 | 95 | 100 | 168 | 76 |

遅い run（`script-test` の合計 418 秒）:

| コールドビルド | 分割数 | 名前順交互 | サイズ順交互 | 連続 | 理想 |
|---|---|---|---|---|---|
| なし | 2 | 238 | 226 | 324 | 209 |
| なし | 3 | 205 | 185 | 255 | 140 |
| なし | 4 | 162 | 146 | 197 | 105 |
| 20 秒 | 2 | 258 | 226 | 344 | 219 |
| 20 秒 | 3 | 205 | 205 | 255 | 146 |
| 20 秒 | 4 | 162 | 146 | 217 | 110 |
| 40 秒 | 2 | 278 | 232 | 364 | 229 |
| 40 秒 | 3 | 205 | 225 | 255 | 153 |
| 40 秒 | 4 | 162 | 146 | 237 | 115 |

読み取れることは次の 3 つである。

- 名前順交互では、`contract-typegen.test.sh` は 2 分割のとき遅い側のシャード（0 始点で 1 番）に入り、3 分割のときは 2 番目に軽いシャード（0 始点で 2 番、速い run で 84 秒）に入る。3 分割ではコールドビルドが 40 秒でも最も遅いシャードは 124 秒（速い run）にとどまる。
- サイズ順交互では、`contract-typegen.test.sh` はサイズの降順で 40 番目（101 ファイル中）で、2 分割のときは 0 始点で 1 番（軽い側、速い run で 115 秒）、3 分割のときは 0 始点で 0 番（最も遅い側、速い run で 125 秒）に入る。
- 名前順交互とサイズ順交互の最も遅いシャードの差は 0〜46 秒で、どちらが短いかは run と分割数によって変わる。コールドビルドを仮定した 3 分割では名前順交互が 2 つの run とも短いか同じである（速い run で 118 秒対 145 秒、124 秒対 165 秒、遅い run で 205 秒対 205 秒、205 秒対 225 秒）。
- ファイルサイズと所要時間の相関係数は速い run で 0.45、遅い run で 0.51 である。`shellcheck.test.sh` は 5,980 バイトで 30 秒、`mise-pin.test.sh` は 145,474 バイトで 14 秒（速い run）かかり、サイズは所要時間の高い予測にはならない。

### cargo を使うテストのビルド

`scripts/tests/contract-typegen.test.sh` の 99 行目は `cargo build -p pelway-contract --features ts-rs --bin export-contract-types --locked` を実行する。`script-test` の中で cargo でビルドするファイルはこの 1 つである [Pelway (2026/12), scripts/tests/contract-typegen.test.sh]。

このビルドを、空の `CARGO_TARGET_DIR` を指定してローカルで計測した。rustc 1.99.1、`--offline`、`CARGO_INCREMENTAL=0`、`CARGO_PROFILE_DEV_DEBUG=0` である。コンパイルしたクレートは 36 で、24 コアでは 6.4 秒、`taskset -c 0,1` で 2 コアに制限すると 9.8 秒であった。`Cargo.lock` と `crates/pelway-contract` は測定時のコミット `98a868361` から `b0ea5724d` まで変わっていない。CI のランナーでは測っていない。

### その他の観測

- `test` ジョブでは、ビルド成果物のキャッシュがキー完全一致で復元されている（1,138,150,148 バイト）のに、最初の nextest のビルドで 218 種のクレート（`serde` などのサードパーティを含む）をコンパイルする。2026-12-12 の Checklane 上の 9 実行はすべて同じであった。同じ速い run の `lint` ジョブは 19 クレートのコンパイルで済んでいる [Checklane (2026/12), 速い run の test ジョブと lint ジョブのログ]。原因は調査していない。
- nextest の実行 52 秒（速い run）の下限は、`pelway-agent-watch` の単一のテスト `send_deadline_covers_secrets_and_curl` の 40.0 秒である。次に長いのは同じ crate の `next_notice_is_sent_while_the_deadline_remains` の 24.0 秒である [Checklane (2026/12), 速い run の nextest の出力]。
- `cargo test --doc --workspace --locked` は 17 クレートすべてで `running 0 tests` である [Checklane (2026/12), 速い run の `Verify` ステップのログ]。
- Checklane の費用は、2026-12-06 から 12-12 までの 7 日間で 2 vCPU が 318 ジョブ 95 分で 189,107 マイクロドル、4 vCPU が 42 ジョブ 84 分で 336,741 マイクロドルである [Checklane (2026/12), ランナーの集計]。

## 先行事例

以下の記述は各資料の内容であり、Pelway への適用は次の「比較」節で扱う。

### git/git

Git の公式リポジトリの GitHub Actions は、Windows のテストを matrix で 10 に分けている。`windows-test` ジョブの抜粋である（2 つの箇所の間は「（中略）」で省いた）。

```yaml
    strategy:
      fail-fast: false
      matrix:
        nr: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]
（中略）
    - name: test
      shell: bash
      run: . /etc/profile && ci/run-test-slice.sh $((${{matrix.nr}} + 1)) 10
```

[git (2026/12), .github/workflows/main.yml の windows-test]

`ci/run-test-slice.sh` の抜粋である。

```sh
TESTS=$(cd t && ./helper/test-tool path-utils slice-tests "$1" "$2" t[0-9]*.sh)

group "Run tests" make --quiet -C t T="$(echo "$TESTS" | tr '\n' ' ')" ||
handle_failed_tests

# We only have one unit test at the moment, so run it in the first slice.
if [ "$1" == "1" ] ; then
	group "Run unit tests" make --quiet -C t unit-tests-test-tool
fi

（訳）最後の節: 現時点で単体テストは 1 つなので、最初のスライスで実行する。
```

[git (2026/12), ci/run-test-slice.sh]

`slice-tests` の抜粋である。

```c
		for (i = 4; i < argc; i++)
			if (stat(argv[i], &st))
				res = error_errno("Cannot stat '%s'", argv[i]);
			else
				string_list_append(&list, argv[i])->util =
					(void *)(intptr_t)st.st_size;
		QSORT(list.items, list.nr, cmp_by_st_size);
		for (i = slice - 1; i < list.nr; i+= slices_total)
			printf("%s\n", list.items[i].string);

（訳）各ファイルのサイズを取ってリストに入れ、サイズの降順（cmp_by_st_size）に並べ、スライス番号から始めてスライス総数おきのファイル名を出力する。
```

[git (2026/12), t/helper/test-path-utils.c の slice-tests]

`cmp_by_st_size` の抜粋である。

```c
static int cmp_by_st_size(const void *a, const void *b)
{
	intptr_t x = (intptr_t)((struct string_list_item *)a)->util;
	intptr_t y = (intptr_t)((struct string_list_item *)b)->util;

	return x > y ? -1 : (x < y ? +1 : 0);
}
```

[git (2026/12), t/helper/test-path-utils.c の cmp_by_st_size]

`x > y` のとき負を返すので、`QSORT` はサイズの降順に並べる。

### Playwright Test

Playwright Test（Microsoft のブラウザ自動テストのテストフレームワーク）は `--shard=x/y` でテストを分割できる。ファイル単位で分割するときの偏りについて、次の注意書きがある。

```
Without the fullyParallel setting, Playwright Test defaults to file-level granularity, meaning entire test files are assigned to shards (note that the same file may be assigned to different shards across different projects). In this case, the number of tests per file can greatly influence shard distribution. If your test files are not evenly sized (i.e., some files contain many more tests than others), certain shards may end up running significantly more tests, while others may run fewer or even none.

（訳）fullyParallel を設定しないとき、Playwright Test はファイル単位で分割する。つまりテストファイル全体が 1 つのシャードに割り当てられる（同じファイルが別のプロジェクトでは別のシャードに割り当てられることはある）。この場合、ファイルごとのテスト数がシャードの分布に大きく影響する。テストファイルの大きさが揃っていないとき（一部のファイルにほかよりはるかに多くのテストがあるとき）、あるシャードははるかに多くのテストを走らせ、別のシャードは少なかったり、まったく走らなかったりする。
```

[Playwright (2026/12), Balancing Shards]

GitHub Actions の例として、matrix に `fail-fast: false` を指定し、`--shard=${{ matrix.shardIndex }}/${{ matrix.shardTotal }}` を渡し、後段に `needs` で受けるジョブを置く構成を掲げている [Playwright (2026/12), GitHub Actions example]。

### cargo-nextest

cargo-nextest 0.9.152 のローカルのヘルプは `--partition` を次のとおり示す。

```
      --partition <PARTITION>
          Test partition, e.g. hash:1/2, count:2/3, or slice:1/3
```

[cargo-nextest (2026/12), cargo nextest run --help]

公式文書はスライス分割とハッシュ分割を説明している。3 つの抜粋である。

```
With sliced partitioning, nextest lists all tests across all specified binaries, then assigns tests to each bucket in a round-robin fashion.

（訳）スライス分割では、nextest は指定したすべてのバイナリのテストを列挙し、各バケットへラウンドロビンで割り当てる。
```

[cargo-nextest (2026/12), Types of partitioning]

```
Unlike with sliced partitioning, adding or removing tests, or changing test filters, will never cause a test to fall into a different bucket.

（訳）スライス分割と違い、テストの追加や削除、テストフィルタの変更によって、テストが別のバケットに入ることはない。
```

[cargo-nextest (2026/12), Types of partitioning]

```
For sufficiently large numbers of tests, hashed sharding produces roughly the same number of tests per bucket. However, smaller test runs may result in an uneven distribution.

（訳）テスト数が十分に多いとき、ハッシュ分割はバケットごとにほぼ同じ数のテストを割り当てる。ただし、小さなテスト実行では分布が偏ることがある。
```

[cargo-nextest (2026/12), Types of partitioning]

### pytest-split

pytest-split（Python の pytest 用プラグイン）は実行時間で均等に分割する。そのために実行時間の記録をリポジトリに置く。

```
First we have to store test durations from a complete test suite run. This produces .test_durations file which should be stored in the repo in order to have it available during future test runs.

（訳）まず、テストスイート全体を 1 回実行した実行時間を保存する。これで .test_durations ファイルができ、今後の実行で使えるようにリポジトリに置く。
```

[pytest-split (2026/12), Usage]

```
However, when there are major changes in the suite compared to what's stored in .test_durations, it's recommended to update the duration information with --store-durations to ensure that the splitting is in balance.

（訳）ただし、.test_durations に記録した内容からテストスイートが大きく変わったときは、分割のバランスを保つために --store-durations で実行時間の記録を更新することが推奨される。
```

[pytest-split (2026/12), Usage]

### GitHub Actions の needs と matrix

公式ドキュメントの contexts リファレンスは、`needs.<job_id>.result` を次のとおり説明する。

```
The result of a job that the current job depends on. Possible values are `success`, `failure`, `cancelled`, or `skipped`.

（訳）現在のジョブが依存するジョブの結果。取りうる値は success、failure、cancelled、skipped である。
```

[GitHub Docs (2026/12), needs context]

この表には、matrix で生成された各ジョブの結果を 1 つの result にまとめる規則は書かれていない。

GitHub Community Discussions には、matrix の 1 ジョブが runner に取られずに打ち切られた run で `needs.<job>.result` が `success` のままだったという報告がある。本文の抜粋である。

```
A matrix leg cancelled because no runner picked it up still leaves `needs.<job>.result` at `success` , though the run concludes `failure` .

（訳）runner に取られずに打ち切られた matrix の 1 ジョブがあっても、needs.<job>.result は success のままになる。run 自体は failure で終わるのに。
```

[GitHub Community (2026/10), Discussion #211624 の本文]

利用者による報告であり、GitHub による見解は確認していない。

## 比較

この節は本調査の判断である。

| 方式 | 採る点と採らない点 | 根拠 |
|---|---|---|
| 名前順交互（cargo-nextest の `slice` と同じ発想） | 採る。決定的で、サイズや時間の記録が要らない | 理想との差は速い run で 2 分割のとき 8 秒、3 分割のとき 31 秒、遅い run で 29 秒と 65 秒 |
| サイズ順交互（git/git の `slice-tests`） | 採らない | サイズと所要時間の相関は 0.45 と 0.51 で、名前順交互に対して安定して短くならない。コールドビルドを仮定した 3 分割では、cargo を使うファイルが最も遅い側のシャードに入る |
| 実行時間で均等分割（pytest-split） | 採らない | 実行時間の記録とその更新の仕組みが要る。`mise.toml` の `script-test` タスクは、テストを追加するときにタスクの定義を編集させない方針（Issue #342）で集めている [Pelway (2026/12), mise.toml の script-test タスク] |
| ハッシュ分割（cargo-nextest の `hash`） | 採らない | 件数は揃うが時間は揃わない [cargo-nextest (2026/12), Types of partitioning] |
| 特定のテストを 1 つのスライスに固定（git/git の単体テスト） | 採らない | どのテストが cargo を使うかを分類する仕組みが `scripts/script-test.sh` に要る。3 分割なら cargo を使うファイルは 2 番目に軽いシャードに入り、固定が要らない |
| matrix ではなくシャードごとに明示したジョブ | 採る | 集約ジョブは `needs.<job_id>.result` をジョブごとに読めばよく、その値は公式ドキュメントに載っている。matrix の集約の規則は公式ドキュメントに記載が無い |
| シャードのジョブで cargo のキャッシュを復元しない | 採る | 3 分割なら `cargo test` のジョブが律速で、コールドビルドの見積もり（20〜40 秒）を吸収する。復元する場合はジョブごとに前準備が数秒増え、`test` ジョブで起きている再コンパイル（原因未調査）と同じ状態になる可能性がある |

分割後の所要時間の見積もりを次に示す。仮定は、シャードのジョブの前準備を 17 秒（checkout 2〜3 秒と mise の導入 10〜14 秒）、集約ジョブを 5 秒、`cargo test` のジョブを速い run で 160 秒（前 26 秒、検査 126 秒、後 8 秒）と遅い run で 258 秒（前 39 秒、検査 211 秒、後 8 秒）とするものである。測定値ではない。

| 案 | 速い run | 遅い run |
|---|---|---|
| 現状（workflow 全体） | 305 秒 | 499 秒 |
| 3 分割（コールドビルド 40 秒） | 165 秒 | 263 秒 |
| 2 分割（コールドビルド 20 秒） | 181 秒 | 280 秒 |
| 2 分割（コールドビルド 40 秒） | 201 秒 | 300 秒 |

## 出典

- [Pelway, 2026/12] hatai/Pelway（コミット `b0ea5724d`）: `.github/workflows/verify.yml`、`mise.toml`、`scripts/script-test.sh`、`scripts/tests/contract-typegen.test.sh`、`docs/dev-environment.md`。
- [Checklane, 2026/12] Checklane. "verify ワークフローの run とジョブの記録（2026-12-12）." 速い run の test ジョブ: https://checklane.sh/runs/cfc7f5f6-5157-4724-b82d-eabab1eddd5f/jobs/45d7ae5e-9537-446b-be59-db14fc41dc92 、同 run の lint ジョブ: https://checklane.sh/runs/cfc7f5f6-5157-4724-b82d-eabab1eddd5f/jobs/d1af0287-0a6f-4d97-a91f-6620f0cdc5c4 、遅い run の test ジョブ: https://checklane.sh/runs/502922e9-eb6d-4e4a-991a-915e955be98b/jobs/e92633cc-3bd6-4ee5-b964-c5a8fe5a272e 。run 一覧とランナーの集計は Checklane の dashboard（https://checklane.sh/）から読んだ。
- [git, 2026/12] Git contributors. "git/git（master）: .github/workflows/main.yml、ci/run-test-slice.sh、t/helper/test-path-utils.c." GitHub. https://github.com/git/git/blob/master/.github/workflows/main.yml 、https://github.com/git/git/blob/master/ci/run-test-slice.sh 、https://github.com/git/git/blob/master/t/helper/test-path-utils.c
- [Playwright, 2026/12] Microsoft. "Sharding — Playwright Test." Playwright Docs. https://playwright.dev/docs/test-sharding
- [cargo-nextest, 2026/12] nextest-rs. "Partitioning test runs in CI." cargo-nextest docs. https://nexte.st/docs/ci-features/partitioning/ 。ヘルプの出典はローカルの `cargo nextest run --help`（cargo-nextest 0.9.152）。
- [pytest-split, 2026/12] jerry-git. "pytest-split README." GitHub. https://github.com/jerry-git/pytest-split
- [GitHub Docs, 2026/12] GitHub. "Contexts reference — needs context." GitHub Docs. https://docs.github.com/en/actions/writing-workflows/choosing-what-your-workflow-does/accessing-contextual-information-about-workflow-runs#needs-context
- [GitHub Community, 2026/10] "needs.<job>.result is success when a matrix leg is cancelled because no runner picked it up · community · Discussion #211624." GitHub Community Discussions. https://github.com/orgs/community/discussions/211624
