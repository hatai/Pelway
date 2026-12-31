# Issue #2012 の作業ログ

- 割合の正本は `client/apps/desktop/rollout.json` に置き、初期値は electron-updater の既定と同じ 100 にした。配布を始める前の値なので、絞るときは別の PR で変える。
- `desktop:rollout` は公開済み Release から元の manifest と配布物を読み、配布物の sha512 と大きさを元の manifest に照らしてから、割合を入れた manifest を手元に作る形にした。Release への書き込みは持たず、偽の GitHub に届くメソッドが GET だけであることを試験で見る。
- 元の manifest が Release に無いと照合する sha512 と size を得られない。release workflow が OS ごとの成果物に `latest*.yml` を入れず、`collect` も落としていたので、Windows の `latest.yml` と Linux の `latest-linux.yml` を集めて添付するように直した。
- 作り直した manifest には、版・ファイル名・sha512・size・公開の日時・stagingPercentage だけを入れる。`releaseNotes` など、検証していない項目は写さない。
- 実際の国内ホストへの接続と Caddy の設定は #761 の範囲なので確かめていない。今回の出力は、ホストが配る manifest の手元の写しである。
