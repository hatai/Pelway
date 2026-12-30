// electron-builder の設定（ADR 0014）。証明書による署名はしない（macOS は ad-hoc の署名だけを付ける）。署名して作るときは electron-builder.signed.config.ts を使う。
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import type { Configuration } from "electron-builder";
import { currentChannel } from "./packaging/channel";
import { listShippedPackages, npmLicensesText } from "./packaging/licenses";
import { forgetArtifacts, recordArtifacts } from "./packaging/sums";

const { appId, productName, executableName, icon, outputDir } = currentChannel(process.env);
const NPM_LICENSES = "out/licenses/npm.txt";

/** このビルドが配布物に詰めたフォルダ。CPU の種類ごとに 1 つある。 */
const appDirs: string[] = [];

const config: Configuration = {
  appId,
  productName,
  icon,
  artifactName: `${executableName}-\${version}-\${os}-\${arch}.\${ext}`,
  // 実行時のアプリの名前（ユーザーデータのフォルダの名前になる）と、Linux の窓を .desktop のアイコンに結ぶ名前。
  extraMetadata: { productName, desktopName: `${executableName}.desktop` },
  directories: { output: outputDir },
  // scripts/install-electron.ts が sha256 を確かめて入れた本体を使い、electron-builder には取りに行かせない。
  electronDist: "node_modules/electron/dist",
  // main・preload・画面は依存ごと 1 つにまとめてあるので、node_modules は入れない。
  files: ["out/{main,preload,renderer}/**", "package.json", "!node_modules"],
  npmRebuild: false,
  beforePack: () => {
    forgetArtifacts(join(import.meta.dirname, outputDir));
    mkdirSync(join(import.meta.dirname, "out/licenses"), { recursive: true });
    writeFileSync(join(import.meta.dirname, NPM_LICENSES), npmLicensesText(listShippedPackages(import.meta.dirname)));
  },
  afterPack: ({ appOutDir }) => {
    appDirs.push(appOutDir);
  },
  afterAllArtifactBuild: ({ outDir, artifactPaths }) => {
    recordArtifacts(outDir, artifactPaths, appDirs);
    return [];
  },
  extraResources: [
    { from: icon, to: "icon.png" },
    { from: NPM_LICENSES, to: "licenses/npm.txt" },
    { from: "node_modules/electron/dist/LICENSE", to: "licenses/electron.txt" },
    // Node.js のライセンスもこのファイルに入っている。
    { from: "node_modules/electron/dist/LICENSES.chromium.html", to: "licenses/chromium.html" },
  ],
  // 正しい値は packaging/verify.ts が別に持つ。ここだけを変えると desktop:verify-package が失敗する。
  electronFuses: {
    runAsNode: false,
    enableNodeOptionsEnvironmentVariable: false,
    enableNodeCliInspectArguments: false,
    enableEmbeddedAsarIntegrityValidation: true,
    onlyLoadAppFromAsar: true,
    grantFileProtocolExtraPrivileges: false,
  },
  // 更新の manifest は自動更新（#760）で足す。
  publish: null,
  linux: { executableName, target: "AppImage", category: "Office", syncDesktopName: true },
  // 既定の古い道具で作った AppImage は、今の Ubuntu などに入っていない libfuse2 が無いと起動しない。
  toolsets: { appimage: "1.0.3" },
  // 署名の証明書の環境変数（CSC_LINK など）がある PC でも使わない。
  win: { executableName, target: "nsis", signExecutable: false },
  // executableName を決めると .app の名前もそれになるので、macOS では決めず、アプリの名前にする。
  // Apple Silicon は署名の無い実行ファイルを起動しないので、証明書の要らない ad-hoc の署名だけを付ける。
  mac: { target: ["dmg", "zip"], identity: "-", hardenedRuntime: false },
};

/** electron-builder のコマンドと、署名の設定と、試験が読む。 */
export default config;
