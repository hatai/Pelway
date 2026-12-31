// 配布版の系統。アプリの名前・ID・アイコンを分け、同じ PC に両方を入れてもユーザーデータが混ざらないようにする。
// 開発版（client:dev）はパッケージにしないので、ここには無い。アイコンは src/main/window-icon.ts が選ぶ。

// 自動更新の取得先は、ここ 1 か所で決める。ホスト名とフォルダの名前は仮で、hatai が決めたら差し替える（#760）。
// `.invalid` はだれも取れない名前なので、差し替えるまでは、どこにもつながらず「取得できませんでした」になる。
const UPDATE_HOST = "https://updates.pelway.invalid";

export const CHANNELS = {
  production: {
    appId: "app.pelway.desktop",
    productName: "Pelway",
    executableName: "pelway",
    icon: "../../../assets/logo/png/pelway-appicon-blue-1024.png",
    updateUrl: `${UPDATE_HOST}/desktop/production/`,
  },
  preview: {
    appId: "app.pelway.desktop.preview",
    productName: "Pelway Preview",
    executableName: "pelway-preview",
    icon: "../../../assets/logo/png/pelway-appicon-dark-1024.png",
    updateUrl: `${UPDATE_HOST}/desktop/preview/`,
  },
} as const;

/** `PELWAY_DESKTOP_CHANNEL` から系統を決める。未設定なら試しの版にし、本番の版は明示したときだけ作る。 */
export function currentChannel(env: Readonly<Record<string, string | undefined>>) {
  const name = env["PELWAY_DESKTOP_CHANNEL"] || "preview";
  if (name !== "production" && name !== "preview") {
    throw new Error(`PELWAY_DESKTOP_CHANNEL は production か preview にする: ${name}`);
  }
  // 系統ごとに分けた置き場所（apps/desktop からの相対パス）。
  return { ...CHANNELS[name], outputDir: `dist/${name}` };
}
