// main の入口。起動手順は start-main.ts にあり、ここは electron の実体を渡すだけにする。
import {
  app,
  BrowserWindow,
  crashReporter,
  dialog,
  ipcMain,
  Menu,
  net,
  protocol,
  safeStorage,
  session,
  shell,
} from "electron";
import electronUpdater from "electron-updater";
import { SafeAppImageUpdater } from "./app-image-updater";
import { startMain } from "./start-main";
import { readFeedUrl } from "./updater";

void startMain(
  { app, BrowserWindow, crashReporter, dialog, ipcMain, Menu, net, protocol, safeStorage, session, shell },
  process.env,
  // 読むと OS に合わせた更新の処理が作られるので、使うときまで読まない。
  () => ({
    updater: process.platform === "linux" ? new SafeAppImageUpdater() : electronUpdater.autoUpdater,
    feedUrl: readFeedUrl(process.resourcesPath),
  }),
);
