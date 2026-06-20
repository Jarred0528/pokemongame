// Temp inspection helper: decode assets/sprites/player.png (filter-0 rows)
// and write a 6x nearest-neighbour upscale to a temp preview PNG.
"use strict";
const fs = require("fs");
const path = require("path");
const zlib = require("zlib");

const SRC = path.resolve(__dirname, "..", "assets", "sprites", "player.png");
const OUT = path.resolve(__dirname, "_preview_player_6x.png");
const SCALE = 6;

const buf = fs.readFileSync(SRC);
const w = buf.readUInt32BE(16);
const h = buf.readUInt32BE(20);

let off = 8;
const idats = [];
while (off < buf.length) {
    const len = buf.readUInt32BE(off);
    const tag = buf.toString("ascii", off + 4, off + 8);
    if (tag === "IDAT") idats.push(buf.slice(off + 8, off + 8 + len));
    off += 12 + len;
}
const raw = zlib.inflateSync(Buffer.concat(idats));

const stride = 1 + w * 4;
const px = [];
for (let y = 0; y < h; y++) {
    if (raw[y * stride] !== 0) throw new Error("Unexpected PNG filter " + raw[y * stride]);
    const row = [];
    for (let x = 0; x < w; x++) {
        const i = y * stride + 1 + x * 4;
        row.push([raw[i], raw[i + 1], raw[i + 2], raw[i + 3]]);
    }
    px.push(row);
}

const W = w * SCALE, H = h * SCALE;
const out = [];
for (let y = 0; y < H; y++) {
    const row = [];
    for (let x = 0; x < W; x++) {
        const p = px[(y / SCALE) | 0][(x / SCALE) | 0];
        if (p[3] === 0) {
            const c = ((((x / 12) | 0) + (((y / 12) | 0))) % 2) ? 90 : 120;
            row.push([c, c + 20, c, 255]);
        } else {
            row.push(p);
        }
    }
    out.push(row);
}

function crc32(b) {
    let t = crc32._t;
    if (!t) {
        t = new Uint32Array(256);
        for (let i = 0; i < 256; i++) {
            let c = i;
            for (let k = 0; k < 8; k++) c = (c & 1) ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
            t[i] = c;
        }
        crc32._t = t;
    }
    let crc = 0xFFFFFFFF;
    for (const byte of b) crc = (crc >>> 8) ^ t[(crc ^ byte) & 0xFF];
    return (crc ^ 0xFFFFFFFF) >>> 0;
}
function chunk(tag, data) {
    const tb = Buffer.from(tag, "ascii");
    const lb = Buffer.allocUnsafe(4);
    lb.writeUInt32BE(data.length, 0);
    const cb = Buffer.allocUnsafe(4);
    cb.writeUInt32BE(crc32(Buffer.concat([tb, data])), 0);
    return Buffer.concat([lb, tb, data, cb]);
}
const ihdr = Buffer.allocUnsafe(13);
ihdr.writeUInt32BE(W, 0);
ihdr.writeUInt32BE(H, 4);
ihdr[8] = 8; ihdr[9] = 6; ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0;
const parts = [];
for (let y = 0; y < H; y++) {
    const r = Buffer.allocUnsafe(1 + W * 4);
    r[0] = 0;
    for (let x = 0; x < W; x++) {
        const p = out[y][x];
        r[1 + x * 4] = p[0]; r[2 + x * 4] = p[1]; r[3 + x * 4] = p[2]; r[4 + x * 4] = p[3];
    }
    parts.push(r);
}
const png = Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
    chunk("IHDR", ihdr),
    chunk("IDAT", zlib.deflateSync(Buffer.concat(parts), { level: 9 })),
    chunk("IEND", Buffer.alloc(0)),
]);
fs.writeFileSync(OUT, png);
console.log("Preview written:", OUT, `${W}x${H}`);
