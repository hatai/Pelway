import { promisify } from "node:util";
import { crc32, deflateRaw } from "node:zlib";

export interface ZipEntry {
  name: string;
  data: Uint8Array;
}

const VERSION = 20;
/** 名前が UTF-8 であることを示すフラグ。 */
const UTF8_NAME = 0x0800;
const DEFLATE = 8;
/** 1980-01-01。中身の時刻はログの行とダンプにあるので、項目には入れない。 */
const DOS_DATE = 0x0021;

function u16(...values: number[]): Buffer {
  const buffer = Buffer.alloc(values.length * 2);
  values.forEach((value, index) => buffer.writeUInt16LE(value, index * 2));
  return buffer;
}
function u32(...values: number[]): Buffer {
  const buffer = Buffer.alloc(values.length * 4);
  values.forEach((value, index) => buffer.writeUInt32LE(value, index * 4));
  return buffer;
}

/** 診断情報の書き出しに要る分だけの zip。4 GiB を超える中身は扱わない。 */
export async function createZip(entries: readonly ZipEntry[]): Promise<Buffer> {
  const files: Buffer[] = [];
  const directory: Buffer[] = [];
  let offset = 0;
  for (const { name, data } of entries) {
    const encodedName = Buffer.from(name);
    const compressed = await promisify(deflateRaw)(data);
    const header = Buffer.concat([
      u16(VERSION, UTF8_NAME, DEFLATE, 0, DOS_DATE),
      u32(crc32(data), compressed.length, data.length),
      u16(encodedName.length, 0),
    ]);
    const file = [u32(0x04034b50), header, encodedName, compressed];
    files.push(...file);
    directory.push(u32(0x02014b50), u16(VERSION), header, u16(0, 0, 0), u32(0, offset), encodedName);
    offset += file.reduce((size, part) => size + part.length, 0);
  }
  const directorySize = directory.reduce((size, part) => size + part.length, 0);
  const end = [u32(0x06054b50), u16(0, 0, entries.length, entries.length), u32(directorySize, offset), u16(0)];
  return Buffer.concat([...files, ...directory, ...end]);
}
