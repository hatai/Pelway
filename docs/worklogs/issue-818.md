# Issue #818 作業ログ

- 担当: devin（swe-2-1-medium）
- branch: `agent/818-ui-components-minimal`
- 時刻は日本時間（JST）

## 2026-12-23

- start: 2026-12-23 20:48 JST
- stop: 2026-12-23 21:23 JST
- 内容:
  - ADR 0014・既存の `packages/ui`・Octane・`@octanejs/testing-library`・トークン生成を調べた。
  - 受け入れ条件ごとに `components.test.tsx`・`dialog.test.tsx`・`styles.test.ts` を先に書き、export と CSS が無い状態で失敗することを確かめた。
  - Button・TextInput（1 行/複数行）・List・Card・Toast・ConfirmDialog・Badge・Banner を props と callback だけで実装した。
  - 確認ダイアログに初期フォーカス・Tab/Shift+Tab のフォーカス循環・Esc・フォーカス復帰を付けた。
  - 色・寸法・書体を `var(--pw-*)` だけにした `components.css` を書き、危険は八角形、注意は三角形と文字ラベルを付けられるようにした。
  - 既存の renderer ビルド検査は stylesheet がトークン CSS と一致することを求めるため、部品 CSS は root import の副作用にせず `@pelway/ui/components.css` として公開した。
- 検証（コマンドと exit code）:
  - `cd client && bun test packages/ui/src/components.test.tsx packages/ui/src/dialog.test.tsx packages/ui/src/styles.test.ts` 0（9 pass）
  - `cd client && bun test apps/desktop/electron.vite.config.test.ts packages/ui/src/styles.test.ts` 0（8 pass）
  - `cd client && bun check` 0
  - `mise run verify` 0（targeted: hk-check, client:verify, script-test）
- 未検証・未決（2026-12-23 時点）:
  - happy-dom は実ブラウザではないため、実ピクセルのレイアウト・ IME 入力・実ブラウザの `:focus-visible` 発火は未検証。部品カタログと axe は Issue の対象外。

## 2026-12-25（レビュー round 1 の修正）

- 担当: claude（claude-opus-5-6）
- 内容: must-fix 6 件を直した。結果と検証は Issue #818 の implementer-record（round 2）に残す。

## 2026-12-25（分割）

- 内容: レビュー round 2 の must-fix で追加行が 848 行になり、split-plan の案 A で分けた。この PR から確認ダイアログを外し、マージ後に別の PR で出す。

## 2026-12-26（確認ダイアログの分割 PR）

- 担当: devin（swe-2-1-medium）
- branch: `agent/818-confirm-dialog`
- 内容:
  - split-plan の 2 本目として、確認ダイアログを `ConfirmDialog`・`dialog.test.tsx`・ダイアログの CSS・export に戻した。
  - レビューで指摘された、重ねたダイアログの最前面だけが Tab と Esc を受ける振る舞いと、`aria-describedby` の確認を含める。
  - danger の確認ではキャンセルを初期フォーカスにし、開いた直後の Enter で危険な操作を確定しないようにした。
  - ネイティブの dialog cancel で state を持たないまま閉じないようにし、重ねた dialog を閉じたあとのフォーカス復帰を実ブラウザに合わせた。
- 検証（コマンドと exit code）:
  - red: `cd client && bun test packages/ui/src/dialog.test.tsx packages/ui/src/styles.test.ts` 1（`ConfirmDialog` の export が無く、フォーカスの CSS 検査が失敗）
  - green: `cd client && bun test packages/ui/src/dialog.test.tsx packages/ui/src/styles.test.ts` 0（7 pass / 0 fail）
  - `cd client && bun check` 0
  - headless Chrome + CDP の実キー入力で、初期フォーカス・Tab/Shift+Tab・Esc・二重表示・フォーカス復帰がすべて pass
