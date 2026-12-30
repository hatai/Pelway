// 署名して作るときの設定。本体の設定を継ぎ、署名できなければ失敗させる。
// 証明書と鍵はここに書かず、electron-builder が読む環境変数で渡す（ADR 0014 の「署名」）。
import type { Configuration } from "electron-builder";
import config from "./electron-builder.config";

const { identity: _adHoc, ...mac } = config.mac ?? {};
const { signExecutable: _unsigned, ...win } = config.win ?? {};

const signed: Configuration = { ...config, forceCodeSigning: true, win, mac: { ...mac, hardenedRuntime: true } };

/** electron-builder の `--config` で渡す。まだどのタスクからも使わない。 */
export default signed;
