# Issue #762 の作業ログ

## 決めたこと

- 台本の全体は、1 本の試験で通す。段ごとの試験はすでにあり、足りないのは、前の段の結果を次の段が引き継ぐことの確認だったため。
- 段は、人が通す台本（`docs/testing/windows-client-dev.md`）に合わせて、担当の引き継ぎまで入れた。
- 偽のサーバーに AI Bot の動きは足さない。サーバーの側の流れは `crates/pelway-http/tests/runner_mention.rs` が確かめていて、偽物に写すとずれるため。
- 必須の検査にはしない。道具の Electron 対応が experimental のため。

## 確かめていないこと

- 本物のサーバーとつないだ台本の全体と、Windows の実機。
