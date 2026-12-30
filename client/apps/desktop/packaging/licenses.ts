// 配布物に入れる、npm の依存のライセンスの一覧を作る。
import { existsSync, readdirSync, readFileSync, realpathSync } from "node:fs";
import { dirname, join } from "node:path";

interface Manifest {
  name: string;
  version: string;
  license?: string;
  dependencies?: Record<string, string>;
}

interface ShippedPackage {
  name: string;
  version: string;
  license?: string | undefined;
  dir: string;
}

const readManifest = (dir: string) => JSON.parse(readFileSync(join(dir, "package.json"), "utf8")) as Manifest;

function findPackage(name: string, from: string): string {
  for (let dir = from; ; dir = dirname(dir)) {
    const candidate = join(dir, "node_modules", name);
    if (existsSync(join(candidate, "package.json"))) return realpathSync(candidate);
    if (dir === dirname(dir)) throw new Error(`${from} の依存 ${name} が見つからない`);
  }
}

/** root の `dependencies` を末端までたどり、自分の包み（@pelway/*）を除いて名前の順に並べる。 */
export function listShippedPackages(root: string): ShippedPackage[] {
  const found = new Map<string, ShippedPackage>();
  const seen = new Set<string>();
  const visit = (dir: string): void => {
    if (seen.has(dir)) return;
    seen.add(dir);
    const { name, version, license, dependencies = {} } = readManifest(dir);
    if (dir !== root && !name.startsWith("@pelway/")) found.set(`${name}@${version}`, { name, version, license, dir });
    for (const dependency of Object.keys(dependencies)) visit(findPackage(dependency, dir));
  };
  visit(root);
  return [...found.keys()].sort().flatMap((key) => found.get(key) ?? []);
}

/** 包みごとに、名前と版の行の下へライセンスの文面を並べる。文面のファイルが無い包みは、宣言した名前だけを出す。 */
export function npmLicensesText(packages: ShippedPackage[]): string {
  return packages
    .map(({ name, version, license, dir }) => {
      const files = readdirSync(dir, { withFileTypes: true })
        .filter((entry) => entry.isFile() && /^(licen[cs]e|copying|notice)/i.test(entry.name))
        .map((entry) => entry.name);
      const texts = files.sort().map((file) => readFileSync(join(dir, file), "utf8").trim());
      if (texts.length === 0 && !license) throw new Error(`${name}@${version} のライセンスが分からない`);
      return [`${name}@${version}`, ...(license ? [license] : []), ...texts].join("\n");
    })
    .join(`\n\n${"-".repeat(80)}\n\n`)
    .concat("\n");
}
