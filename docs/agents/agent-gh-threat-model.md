# agent-gh の一時 pre-push フックの脅威モデル

## 目的

`scripts/agent-gh` が `git push` のたびに生成する一時 pre-push フックと、そのフックから起動する検査用 Bash スクリプトが、shell の起動時の環境注入で動作を差し替えられないようにする。この文書は、どこまでを防御対象にし、どこを防御対象にしていないかを示す。

## 守る対象

一時 pre-push フックが行う検査は次の 3 つである。

- push するコミットの author と committer が、使った役割の GitHub App 名義であること
- 送るブランチの木が `mise run verify` の通った木の印と一致すること
- `dev` 役の push の差分が pr-size の上限内か、記録された例外があること

この脅威モデルで守るのは、これらの検査が shell の起動時の仕組みで省かれたり、結果を変えられたりしないことである。GitHub への push そのものを強制的に止める最後の境界は、クライアント側の `agent-gh` ではなく GitHub 側の ruleset とレビュー運用である。

## 攻撃者の能力と防御の境界

攻撃者は、`agent-gh` を起動する shell の環境変数を操作できるものとする。ただしこの Issue の防御対象は、Git が起動した一時 pre-push フックと、そのフックから `agent-gh` が起動する Bash ゲートのプロセスだけである。

外側の `scripts/agent-gh` 自体も Bash スクリプトである。`BASH_ENV` が指すファイルは、非対話 Bash がスクリプトの先頭行を実行する前に読まれる。したがって、攻撃者が `agent-gh` の起動前の環境を自由に決められる end-to-end の状況まで、クライアント側のスクリプトだけで防ぐことはできない。ここでの防御は、正しく起動した `agent-gh` が作るフックとゲートを硬化するものである。

## shell 起動時の注入として対象にするもの

次の環境経路を対象にする。

- `BASH_ENV`: 非対話 Bash がスクリプト実行前に読むファイル
- `ENV`: 対応する shell が起動時に読むファイル
- `SHELLOPTS`: Bash の起動時の shell option を変える変数
- `BASH_FUNC_*`: Bash が環境から import する exported function

`BASH_FUNC_*` は厳密には shell の初期化変数ではない。しかし、`git` や `bash` などのコマンド名を関数で差し替えられるため、同等の注入経路として扱う。

## 現在の防御

一時 pre-push フックは POSIX shell で書かれ、`#!/bin/sh` で実行される。Dash などの POSIX shell は `BASH_ENV`・`SHELLOPTS`・`BASH_FUNC_*` を Bash と同じ意味では読まない。`/bin/sh` が Bash の場合も POSIX モードでは `BASH_ENV` を実行しないが、環境から関数は import されるため、フックは最初に Bash が import した関数を落とす。`/bin/sh` が Bash の場合は `SHELLOPTS` と `BASHOPTS` も import されるが、その値は外側の Bash である `agent-gh` の現在の option を反映する。起動時の `SHELLOPTS`・`BASHOPTS` を攻撃者が制御できる場合は外側の `agent-gh` 本体がすでに影響を受けるため、この Issue の境界では外側の本体と同じ扱いとする。

フックから `scripts/agent-gh-verify-gate` と `scripts/agent-gh-pr-size-gate` を呼ぶときは、`scripts/agent-gh-clean-env` を通す。この helper は `env -i` で許可リストの変数だけを残し、指定されたコマンドに `exec` で置き換わる。許可リストに `BASH_ENV`・`ENV`・`SHELLOPTS`・`BASH_FUNC_*` は含まれない。`GIT_CONFIG`・`GIT_CONFIG_COUNT`・`GIT_CONFIG_KEY_*`・`GIT_CONFIG_VALUE_*` も含まれない。

許可リストは、一般の環境変数を攻撃から守る境界ではない。Bash ゲートの動作に必要な変数を残しつつ、shell 起動時の注入経路を確実に落とすための手段である。残す変数は `scripts/agent-gh-clean-env` のコードが正本である。

core.hooksPath の解釈と元の pre-push の起動は `scripts/agent-gh-run-original-hook` に委譲する。NUL 区切りの `git config` 出力を Python で読むため、タブや改行を含むパスを shell の文字列分割で壊さない。Python は `python3 -I` で起動し、Python 側の環境変数による import 経路の注入を抑える。

## 対象外と残存リスク

- dev の gh 許可リスト: この文書は一時 pre-push フックを対象にし、gh 経路の許可範囲は対象外である。許可範囲の説明は `scripts/agent-gh` に書く。workflow_dispatch は #1030 の replay 評価用に `pullfrog.yml` の `ref=main` だけを許し、field は `ref` と単純な `inputs[名前]` だけに絞る。inputs の中身は検査しない。したがって main の workflow が受け取る prompt は任意であり、この残存リスクは許可の説明に明記する。起動した run は job の `id-token: write` で Pullfrog 側の権限を得て、workflow に書かれた LLM 提供元の secrets を env に持つ。review 系の prompt では Pullfrog が PR に投稿しうるため、任意の prompt を渡せることは単なる実行時間の消費より重い残存リスクである。
- 外側の `scripts/agent-gh` 本体: `BASH_ENV` は本体の先頭行より先に実行される。本体を含めた end-to-end の防御はクライアント側だけでは実現できない。
- `PATH` の差し替え: `git`・`bash`・`python3`・`gh` などのコマンド解決を変えられる。これは既知の別経路であり、この Issue の防御対象ではない。
- 一般の環境変数: `HOME`・`TMPDIR`・`CDPATH`・`IFS`・ロケール・proxy・証明書の変数などは、正常な動作にも必要なものがあり、一律には排除できない。これらによる振る舞いの変化は残存リスクである。
- 元の pre-push フック: 利用者またはリポジトリが置く任意の処理であり、呼び出し元の環境をほぼそのまま引き継いで呼ぶ。ただし Python helper 経由の起動では、C/POSIX ロケールのとき PEP 538 の強制により `LC_CTYPE=C.UTF-8` が入ることがある。Bash で書かれた元のフックは `BASH_ENV` の影響を受ける。ただし元のフックは名義確認・verify ゲート・pr-size ゲートの後に呼ばれ、Git が送る sha は pre-push の前に決まっているため、元のフックがこれらのゲートの判定を回避することはできない。元のフックは push を止めることはできる。
- クライアント側の回避: 実装担当は自分のローカル環境を制御できる。`agent-gh` の制限は事故防止と defense-in-depth であり、意図的な bypass に対する最終的な境界ではない。最終的な境界は GitHub 側の ruleset、必須チェック、レビュー、QA の運用である。

## 検証

- `bash scripts/tests/agent-gh.test.sh` の `shell_env_hook_block` は、`BASH_ENV` が Bash の一時フックを即座に成功させる内容でも、不正な名義のコミットを含む push が止まることを確かめる。
- `bash scripts/tests/agent-gh.test.sh` の `shell_env_valid_push` は、同じ `BASH_ENV` の下で、正しい名義の小さい push が verify ゲートと pr-size ゲートを通ることを確かめる。
- `bash scripts/tests/agent-gh.test.sh` の `shell_env_gate_block` は、Bash ゲートだけを成功させる `BASH_ENV` があっても、verify の印が無い push が止まることを確かめる。
- `bash scripts/tests/agent-gh.test.sh` の `gate_bash_env_pr_size` は、pr-size ゲートだけを成功させる `BASH_ENV` があっても、上限超えの push が止まることを確かめる。
- `bash scripts/tests/agent-gh.test.sh` の `orighook_empty_path` は、core.hooksPath が空文字のときに既定の hooks dir の元の pre-push を見逃さないことを確かめる。
- `bash scripts/tests/agent-gh-clean-env.test.sh` は、`BASH_ENV`・`ENV`・`SHELLOPTS`・`BASH_FUNC_*` が子プロセスに残らず、許可リストの変数とコマンド引数が保たれることを確かめる。
