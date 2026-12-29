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

/** 切れたままにするリンク。直せない理由があるものだけを、リンク元とリンク先の組で置く。 */
const KNOWN_BROKEN: { source: string; targets: string[]; reason: string }[] = [
  {
    source: ".agents/skills/podman/SKILL.md",
    reason: "外部のスキル。skills-lock.json のハッシュで固定していて直せない",
    targets: [
      "../../../security/hardening/container-hardening/",
      "../../orchestration/kubernetes-ops/",
      "../docker-management/",
    ],
  },
  {
    source: "docs/technical/v0.7/consultations/draft-snapshot.md",
    reason: "凍結した写し。写す前の置き場所を基準にしたリンクを残す",
    targets: [
      "03-ai-bot-runtime.md",
      "07-performance-plan.md",
      "08-decisions-open.md",
      "08-decisions-open.md#u01",
      "08-decisions-open.md#u06",
      "09-sources.md",
      "11-integrations.md",
      "12-communication-secrecy.md",
      "13-operational-defaults.md",
    ],
  },
  {
    source: "docs/technical/v0.7/sources/addenda/2026-11-09-best-effort-cancel/proposal-v0.1.md",
    reason: "凍結した原本の写し。写していない文書へのリンクを残す",
    targets: [
      "../../reviews/v0.6-snapshot/pelway-technical-docs/08-decisions-open.md",
      "../../reviews/v0.6-snapshot/pelway-technical-docs/11-integrations.md",
    ],
  },
  {
    source: "docs/technical/v0.7/sources/addenda/2026-11-09-best-effort-cancel/proposal-v0.2.md",
    reason: "凍結した原本の写し。写していない文書へのリンクを残す",
    targets: [
      "../../reviews/technical-s1-policy-addendum-draft.md",
      "../../reviews/v0.6-snapshot/pelway-technical-docs/08-decisions-open.md",
      "../../reviews/v0.6-snapshot/pelway-technical-docs/11-integrations.md",
    ],
  },
  {
    source: "docs/technical/v0.7/sources/addenda/2026-11-09-secrecy/operational-defaults-disposition-v0.1.md",
    reason: "凍結した原本の写し。写していない文書へのリンクを残す",
    targets: [
      "../../reviews/technical-operational-defaults-input-2026-11-09.md",
    ],
  },
  {
    source: "docs/technical/v0.7/sources/addenda/2026-11-09-secrecy/secrecy-addendum-v0.1.md",
    reason: "凍結した原本の写し。写していない文書へのリンクを残す",
    targets: [
      "../../delivery-v0.6/README.md",
      "../../delivery-v0.6/final-confirmation.md",
    ],
  },
  {
    source: "docs/technical/v0.7/sources/addenda/2026-11-09-secrecy/secrecy-addendum-v0.2.md",
    reason: "凍結した原本の写し。写していない文書へのリンクを残す",
    targets: [
      "../../delivery-v0.6/README.md",
      "../../delivery-v0.6/final-confirmation.md",
    ],
  },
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

/**
 * YAML の front matter を、行番号を変えずに空行へ置き換える。残すと見出しとして読まれる。
 * 水平線に挟まれただけの本文を消さないよう、YAML の対応表として読めるものだけを除く。
 */
function blankFrontMatter(src: string): string {
  const m = /^---[ \t]*\r?\n([\s\S]*?)\n---[ \t]*(?=\r?\n|$)/.exec(src);
  if (!m) return src;
  try {
    const data = Bun.YAML.parse(m[1]);
    if (typeof data !== "object" || data === null || Array.isArray(data)) return src;
  } catch { return src; }
  return m[0].replace(/[^\n]/g, "") + src.slice(m[0].length);
}

function parse(source: string): Doc {
  const text = blankFrontMatter(source);
  const targets: string[] = [], anchors = new Set<string>(), seen = new Map<string, number>();
  // 行の途中の HTML のタグは、ただの文字と同じ text で届く。印を付けておき、コードの中のものは印を消して除く。
  const [open, close] = ["\uE000", "\uE001"];
  const markedTag = new RegExp(`${open}([^${close}]*)${close}`, "g");
  const plain = (s: string) => s.replaceAll(open, "").replaceAll(close, "");
  const fromHtml = (html: string) => {
    for (const m of html.replace(/<!--[\s\S]*?(?:-->|$)/g, "").matchAll(/<[a-z](?:"[^"]*"|'[^']*'|[^'">])*>/gi)) {
      // 属性を前から順に全部読む。欲しい属性だけを探すと、ほかの属性の値の中の href= を拾う。
      for (const [, name, dq, sq, bare] of m[0].replace(/^<[^\s/>]+/, "").matchAll(/([^\s"'<>/=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?/g)) {
        const value = dq ?? sq ?? bare ?? "";
        if (/^(id|name)$/i.test(name)) anchors.add(value);
        else if (/^(href|src)$/i.test(name)) targets.push(value);
      }
    }
    return "";
  };
  const rendered = Bun.markdown.render(text, {
    text: (s) => (/^<[/a-z!][\s\S]*>$/i.test(s) ? open + s + close : s),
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
  return load(dest).anchors.has(anchor) || /^top$/i.test(anchor) ? null : `見出しがありません（${dest} の #${anchor}）`;
}

const sources = [...files].filter((p) => p.endsWith(".md") && stat(p)?.isFile()).sort();
if (!sources.length) die("Markdown が 1 件も見つかりません");
let total = 0, bad = 0;
const known = new Map(KNOWN_BROKEN.map((k) => [k.source, new Set(k.targets)]));
const stillBroken = new Set<string>();
for (const source of sources) {
  for (const { target, line } of load(source).links) {
    total++;
    const reason = broken(source, target);
    if (reason && known.get(source)?.has(target)) stillBroken.add(`${source} ${target}`);
    else if (reason) { bad++; console.error(`${source}:${line || "?"}: ${target}: ${reason}`); }
  }
}
if (bad) {
  console.error(`doc-links-check: ${bad} 件のリンクが切れています。リンクを直してください`);
  process.exit(1);
}
// 要らなくなった例外を残すと、後で切れたリンクを見逃す。リンク元のファイルがあるときだけ確かめる。
const unused = KNOWN_BROKEN.filter((k) => files.has(k.source))
  .flatMap((k) => k.targets.map((t) => `${k.source} ${t}`)).filter((k) => !stillBroken.has(k));
if (unused.length) {
  for (const k of unused) console.error(`doc-links-check: 例外のリンクは切れていません。KNOWN_BROKEN から外してください: ${k}`);
  process.exit(1);
}
console.log(`doc-links-check: ${sources.length} 件の Markdown のリンク ${total} 件に、新しい切れはありません（例外 ${stillBroken.size} 組）`);
