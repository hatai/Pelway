#!/usr/bin/env bun
/**
 * リポジトリの Markdown の相対リンクと `#アンカー` の先があることを確かめる（mise run doc-links-check）。
 *
 * リンク先は git が管理するファイル（未追跡で無視されていないものを含む）から探す。手元にだけある
 * ファイルへのリンクを通さないため。外部の URL は対象外。
 *
 * 使い方: bun scripts/doc-links-check.ts [<root>]
 * 終了コード: 0 = 切れが無い、1 = 切れがある、2 = 検査できない
 */
import { spawnSync } from "node:child_process";
import { lstatSync, readFileSync } from "node:fs";
import { dirname, join, normalize } from "node:path/posix";

/** 切れたリンクを許す Markdown。直せない理由があるものだけを、理由と一緒に置く。 */
const SKIPPED_SOURCES: { prefix: string; reason: string }[] = [
  { prefix: ".agents/skills/podman/", reason: "外部のスキル。中身を skills-lock.json のハッシュで固定していて、元のリポジトリの隣のスキルを指すリンクを直せない" },
  { prefix: "docs/technical/v0.7/consultations/draft-snapshot.md", reason: "凍結した写し。写す前の置き場所を基準にしたリンクを、当時の内容のまま残す" },
  { prefix: "docs/technical/v0.7/sources/", reason: "凍結した原本の写し。写していない文書へのリンクを、当時の内容のまま残す" },
];

type Link = { target: string; line: number };
type Doc = { links: Link[]; anchors: Set<string> };

const die = (msg: string): never => {
  console.error(`doc-links-check: ${msg}`);
  process.exit(2);
};
const decode = (s: string) => {
  try { return decodeURIComponent(s); } catch { return s; }
};

/** GitHub が見出しに付ける id。文字・数字・結合文字・`_`・`-` を残し、空白を `-` にする。 */
const slug = (heading: string) =>
  heading.trim().toLowerCase().replace(/[^\p{L}\p{M}\p{N}\p{Pc}\- ]/gu, "").replaceAll(" ", "-");

/** YAML の front matter を、行番号を変えずに空行へ置き換える。残すと見出しとして読まれる。 */
const blankFrontMatter = (src: string) =>
  src.replace(/^---\r?\n[\s\S]*?\n---[ \t]*(?=\r?\n|$)/, (m) => m.replace(/[^\n]/g, ""));

function parse(source: string): Doc {
  const text = blankFrontMatter(source);
  const targets: string[] = [], anchors = new Set<string>(), seen = new Map<string, number>();
  // 行の途中の HTML のタグは、ただの文字と同じ text で届く。印を付けておき、コードの中のものは印を消して除く。
  const mark = "\uE000";
  const markedTag = new RegExp(`${mark}(<[^>]*>)`, "g");
  const plain = (s: string) => s.replaceAll(mark, "");
  const fromHtml = (html: string) => {
    for (const m of html.replace(/<!--[\s\S]*?(?:-->|$)/g, "").matchAll(/<[a-z][^>]*>/gi)) {
      for (const [, name, dq, sq] of m[0].matchAll(/\s(id|name|href|src)\s*=\s*(?:"([^"]*)"|'([^']*)')/gi)) {
        const value = dq ?? sq ?? "";
        if (/^(id|name)$/i.test(name)) anchors.add(value);
        else targets.push(value);
      }
    }
    return "";
  };
  const rendered = Bun.markdown.render(text, {
    text: (s) => (/^<[/a-z!][\s\S]*>$/i.test(s) ? mark + s : s),
    codespan: plain,
    code: () => "",
    link: (children, { href }) => { targets.push(href); return children; },
    image: (_alt, { src }) => { targets.push(src); return ""; },
    html: fromHtml,
    heading: (children) => {
      const base = slug(children.replace(markedTag, ""));
      let id = base, n = seen.get(base) ?? 0;
      while (seen.has(id)) id = `${base}-${++n}`;
      seen.set(base, n);
      seen.set(id, seen.get(id) ?? 0);
      anchors.add(id);
      return children;
    },
  });
  for (const [, tag] of rendered.matchAll(markedTag)) fromHtml(tag);
  // パーサーは位置を返さないので、リンク先の文字列を前から順に探して行番号にする。
  const from = new Map<string, number>();
  const links = targets.map((target) => {
    let at = text.indexOf(target, from.get(target) ?? 0);
    while (at >= 0 && /[^\s)>"'\]]/.test(text.charAt(at + target.length))) at = text.indexOf(target, at + 1);
    if (at < 0) return { target, line: 0 };
    from.set(target, at + target.length);
    return { target, line: text.slice(0, at).split("\n").length };
  });
  return { links, anchors };
}

const root = process.argv[2] ?? ".";
const ls = spawnSync("git", ["-C", root, "ls-files", "-z", "--cached", "--others", "--exclude-standard"], { maxBuffer: 64 * 1024 * 1024 });
if (ls.status !== 0) die(`git ls-files に失敗しました: ${ls.stderr}`);
const stat = (p: string) => lstatSync(join(root, p), { throwIfNoEntry: false });
const files = new Set(ls.stdout.toString("utf8").split("\0").filter((p) => p && stat(p)));
const dirs = new Set<string>(["."]);
for (const f of files) for (let d = dirname(f); !dirs.has(d); d = dirname(d)) dirs.add(d);

const docs = new Map<string, Doc>();
const load = (path: string): Doc => {
  let doc = docs.get(path);
  if (!doc) docs.set(path, (doc = parse(readFileSync(join(root, path), "utf8"))));
  return doc;
};

/** 切れている理由。切れていなければ null。 */
function broken(source: string, target: string): string | null {
  if (target === "" || /^[a-z][a-z0-9+.-]*:/i.test(target) || target.startsWith("//")) return null;
  const hash = target.indexOf("#");
  const [rawPath, query] = (hash < 0 ? target : target.slice(0, hash)).split("?", 2);
  const path = decode(rawPath);
  // `?plain=1#L10` のように表示の仕方を変えたリンクの # は、見出しではない。
  const anchor = hash < 0 || query !== undefined ? "" : decode(target.slice(hash + 1));
  let dest = source;
  if (path) {
    dest = normalize(path.startsWith("/") ? path.slice(1) || "." : join(dirname(source), path)).replace(/(.)\/$/, "$1");
    if (!files.has(dest) && !dirs.has(dest)) return `リンク先がありません（${dest}）`;
  }
  if (!anchor || !dest.endsWith(".md") || !files.has(dest)) return null;
  return load(dest).anchors.has(anchor) ? null : `見出しがありません（${dest} の #${anchor}）`;
}

const sources = [...files].filter((p) => p.endsWith(".md") && stat(p)?.isFile()).sort();
if (!sources.length) die("Markdown が 1 件も見つかりません");
let total = 0, bad = 0;
const usedSkips = new Set<string>();
for (const source of sources) {
  const skip = SKIPPED_SOURCES.find((s) => source.startsWith(s.prefix));
  for (const { target, line } of load(source).links) {
    total++;
    const reason = broken(source, target);
    if (reason && skip) usedSkips.add(skip.prefix);
    else if (reason) { bad++; console.error(`${source}:${line || "?"}: ${target}: ${reason}`); }
  }
}
if (bad) {
  console.error(`doc-links-check: ${bad} 件のリンクが切れています。リンクを直してください`);
  process.exit(1);
}
// 要らなくなった例外を残すと、後で切れたリンクを見逃す。対象のファイルがあるときだけ確かめる。
const unused = SKIPPED_SOURCES.filter((s) => !usedSkips.has(s.prefix) && sources.some((p) => p.startsWith(s.prefix)));
if (unused.length) {
  for (const s of unused) console.error(`doc-links-check: 例外 ${s.prefix} に切れたリンクがありません。SKIPPED_SOURCES から外してください`);
  process.exit(1);
}
console.log(`doc-links-check: ${sources.length} 件の Markdown のリンク ${total} 件に切れはありません`);
