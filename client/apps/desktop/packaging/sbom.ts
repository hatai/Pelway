// 配布物ごとの SBOM（CycloneDX 1.6 の JSON）を、配布物の隣の `<配布物の名前>.cdx.json` に書く（`mise run desktop:sbom`）。
// 依存は 1 つにまとめて asar に入れているので、配布物を走査する道具では見つからない。ライセンスの一覧と同じ所から作る。
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { join } from "node:path";
import { currentChannel } from "./channel";
import { listShippedPackages } from "./licenses";
import { verifiedChecksums } from "./sums";

interface Component {
  type: "application" | "framework" | "library";
  name: string;
  version: string;
  purl?: string;
  licenses?: [{ expression: string } | { license: { name: string } }];
}

/** `SEE LICENSE IN …` と `UNLICENSED` は npm だけの書き方で、SPDX の式ではない。 */
const licenseEntry = (license: string) =>
  /^(SEE LICENSE|UNLICENSED$)/.test(license) ? { license: { name: license } } : { expression: license };

/** sumLine は SHA256SUMS の 1 行。 */
export function artifactSbom(
  sumLine: string,
  app: { name: string; version: string },
  runtime: { electron: string; chrome: string; node: string },
  packages: ReturnType<typeof listShippedPackages>,
) {
  const [content, artifact] = sumLine.split("  ");
  const components: Component[] = [
    { type: "framework", name: "electron", version: runtime.electron, purl: `pkg:npm/electron@${runtime.electron}` },
    { type: "framework", name: "chromium", version: runtime.chrome },
    { type: "framework", name: "node", version: runtime.node, purl: `pkg:generic/node@${runtime.node}` },
    ...packages.map(({ name, version, license }) => ({
      type: "library" as const,
      name,
      version,
      purl: `pkg:npm/${name.replace("@", "%40")}@${version}`,
      ...(license ? { licenses: [licenseEntry(license)] as [ReturnType<typeof licenseEntry>] } : {}),
    })),
  ];
  return {
    bomFormat: "CycloneDX",
    specVersion: "1.6",
    version: 1,
    metadata: {
      component: {
        type: "application",
        ...app,
        hashes: [{ alg: "SHA-256", content }],
        properties: [{ name: "pelway:artifact", value: artifact }],
      },
    },
    components,
  };
}

if (import.meta.main) {
  const desktop = join(import.meta.dirname, "..");
  const { productName, outputDir } = currentChannel(process.env);
  const { version } = JSON.parse(readFileSync(join(desktop, "package.json"), "utf8")) as { version: string };
  // Chromium と Node.js の版は Electron の本体だけが知っている。画面を開かず、Node として動かして聞く。
  const electron = createRequire(import.meta.url)("electron") as unknown as string;
  const runtime = JSON.parse(
    execFileSync(electron, ["-p", "JSON.stringify(process.versions)"], {
      encoding: "utf8",
      env: { ...process.env, ELECTRON_RUN_AS_NODE: "1" },
    }),
  ) as { electron: string; chrome: string; node: string };
  const packages = listShippedPackages(desktop);
  for (const line of verifiedChecksums(join(desktop, outputDir))) {
    const file = `${line.slice(66)}.cdx.json`;
    const sbom = artifactSbom(line, { name: productName, version }, runtime, packages);
    writeFileSync(join(desktop, outputDir, file), `${JSON.stringify(sbom, null, 2)}\n`);
    console.log(`${file}: ${sbom.components.length} 件`);
  }
}
