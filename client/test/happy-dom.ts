// Vitest の happy-dom 環境で動く部品の試験の前に読み込み、描画した部品を各試験のあとに片付ける。
import { cleanup } from "@octanejs/testing-library";
import { afterEach } from "vitest";

afterEach(cleanup);
