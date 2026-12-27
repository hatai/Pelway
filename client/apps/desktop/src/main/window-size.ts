/**
 * 窓の中身の大きさと、それより小さくできない窓の大きさ。最初は、3 列が並ぶ幅で開く。
 * 幅と最小の大きさはデザイントークンの値で、window-size.test.ts が正本と合わせる。
 */
export const WINDOW_SIZE = { width: 1440, height: 900, minWidth: 960, minHeight: 640 } as const;
