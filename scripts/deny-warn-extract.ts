// cargo deny check advisories の出力（人間可読形式）を stdin で受け、unmaintained /
// unsound の advisory を警告行として標準出力に出す。終了コードは常に 0（この抽出は
// 警告の表示であって検査の成否では無いため）。deny-check（scripts/deny-check.ts）が使う。
// 見つからないときは何も出さない。
//
// 出力（見つかったとき）:
//   warning: unmaintained / unsound の advisory があります（検査は失敗しません）:
//   warning: <RUSTSEC-ID> <cargo-deny の診断の1行目（error[unmaintained]: … など）>
//
// advisory の ID は正規表現で抜く（樹形図の接頭辞の付き方に依存しないため）。診断内の
// Advisory URL 行も同じ ID を含むため、ID 行より先に現れても結果は同じ。
//
// テスト: scripts/tests/deny-warn-extract.test.sh（cargo-deny の実際の出力を写した固定サンプルで確かめる）。

export function extractWarnings(text: string): string[] {
  const out: string[] = [];
  let title = "";
  let keep = false;
  for (const line of text.split(/\r?\n/)) {
    if (/^error\[(unmaintained|unsound)\]:/.test(line)) {
      title = line;
      keep = true;
      continue;
    }
    const m = keep ? line.match(/RUSTSEC-[0-9]{4}-[0-9]+/) : null;
    if (m) {
      out.push(`warning: ${m[0]} ${title}`);
      keep = false;
    }
  }
  return out;
}

if (import.meta.main) {
  const text = await new Response(Bun.stdin.stream()).text();
  const warnings = extractWarnings(text);
  if (warnings.length > 0) {
    console.log("warning: unmaintained / unsound の advisory があります（検査は失敗しません）:");
    for (const w of warnings) console.log(w);
  }
  process.exit(0);
}
