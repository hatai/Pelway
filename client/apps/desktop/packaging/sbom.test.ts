import { expect, test } from "bun:test";
import { artifactSbom } from "./sbom";

const HASH = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";
const app = { name: "Pelway", version: "1.2.3" };
const runtime = { electron: "45.8.2", chrome: "150.0.1", node: "26.1.0" };
const packages = [
  { name: "octane", version: "0.45.0", license: "MIT", dir: "/x" },
  { name: "@scope/a", version: "1.0.0", license: "MIT OR Apache-2.0", dir: "/y" },
  { name: "custom", version: "2.0.0", license: "SEE LICENSE IN LICENSE", dir: "/z" },
  { name: "undeclared", version: "3.0.0", dir: "/w" },
];

test("SBOM は、どの配布物のものかを名前と sha256 で示す", () => {
  const sbom = artifactSbom(`${HASH}  pelway-1.2.3-linux-x86_64.AppImage`, app, runtime, packages);
  expect(sbom).toMatchObject({ bomFormat: "CycloneDX", specVersion: "1.6" });
  expect(sbom.metadata.component).toEqual({
    type: "application",
    name: "Pelway",
    version: "1.2.3",
    hashes: [{ alg: "SHA-256", content: HASH }],
    properties: [{ name: "pelway:artifact", value: "pelway-1.2.3-linux-x86_64.AppImage" }],
  });
});

test("SBOM に、Electron・Chromium・Node.js と npm の依存がすべて入る", () => {
  const { components } = artifactSbom(`${HASH}  a.zip`, app, runtime, packages);
  expect(components.map(({ name, version }) => `${name}@${version}`)).toEqual([
    "electron@45.8.2",
    "chromium@150.0.1",
    "node@26.1.0",
    "octane@0.45.0",
    "@scope/a@1.0.0",
    "custom@2.0.0",
    "undeclared@3.0.0",
  ]);
  expect(components[4]?.purl).toBe("pkg:npm/%40scope/a@1.0.0");
});

test("SPDX の式として書けないライセンスは、名前として書く", () => {
  const { components } = artifactSbom(`${HASH}  a.zip`, app, runtime, packages);
  expect(components.slice(4).map(({ licenses }) => licenses)).toEqual([
    [{ expression: "MIT OR Apache-2.0" }],
    [{ license: { name: "SEE LICENSE IN LICENSE" } }],
    undefined,
  ]);
});
