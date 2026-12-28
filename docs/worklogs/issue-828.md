# Issue #828 の作業ログ

CI から `libfontconfig1-dev` を入れる手順を外した。使うのは Slint の画面のビルドだけで、その依存は #826 で無くなった。

## 決めたこと

- `verify.yml` の 3 か所のほか、`nightly.yml` の 2 か所も外す。Issue は `verify.yml` だけを挙げているが、同じ理由で入れていたため。hatai は、この作業を続けて始めることを認めている。
- Issue は push を hatai が行うとしているが、Claude Code のスレッドから push する。根拠だった手順書の決まりは無くなり、今は `docs/superpowers/specs/agent-team.md` が、workflow の変更もほかのパスと同じ条件で扱うとしているため。
- 作業ログを新しく作らない既定（skill `implement-issue` の `references/memo.md`）から外れる。根拠は #828 の受け入れ条件で、範囲はこのファイルだけ。
