import { crc32, inflateRawSync } from "node:zlib";

/** 試験用。中央ディレクトリをたどって zip を読み、CRC も確かめる。 */
export function readZip(zip: Buffer): Map<string, Buffer> {
  const end = zip.lastIndexOf(Buffer.from("PK\x05\x06", "latin1"));
  const entries = new Map<string, Buffer>();
  let at = zip.readUInt32LE(end + 16);
  for (let count = zip.readUInt16LE(end + 10); count > 0; count--) {
    if (zip.readUInt32LE(at) !== 0x02014b50) throw new Error("中央ディレクトリが壊れています");
    const [compressed, nameLength, local] = [
      zip.readUInt32LE(at + 20),
      zip.readUInt16LE(at + 28),
      zip.readUInt32LE(at + 42),
    ];
    const name = zip.toString("utf8", at + 46, at + 46 + nameLength);
    if (zip.readUInt32LE(local) !== 0x04034b50) throw new Error("ローカルヘッダーが壊れています");
    const start = local + 30 + zip.readUInt16LE(local + 26) + zip.readUInt16LE(local + 28);
    const data = inflateRawSync(zip.subarray(start, start + compressed));
    if (crc32(data) !== zip.readUInt32LE(at + 16)) throw new Error(`CRC が違います: ${name}`);
    entries.set(name, data);
    at += 46 + nameLength;
  }
  return entries;
}
