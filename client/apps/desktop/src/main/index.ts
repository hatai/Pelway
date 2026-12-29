// main の入口。起動手順は start-main.ts にあり、ここは electron の実体を渡すだけにする。
import { app, BrowserWindow, ipcMain, net, protocol, safeStorage, session, shell } from "electron";
import { startMain } from "./start-main";

void startMain({ app, BrowserWindow, ipcMain, net, protocol, safeStorage, session, shell }, process.env);
