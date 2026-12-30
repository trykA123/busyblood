#!/bin/sh
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
CORPUS_DIR="${1:-/tmp/busyblood-bench}"
ORACLE_BIN="${ORACLE_BIN:-$REPO_ROOT/bin}"
FORCE="${FORCE:-0}"

mkdir -p "$CORPUS_DIR" "$CORPUS_DIR/img"

need_file() {
  if [ "$FORCE" = "1" ] || [ ! -s "$1" ]; then
    return 0
  fi
  return 1
}

echo "[gen-corpus] target=$CORPUS_DIR oracle=$ORACLE_BIN"

# 1-8 & 11-16. Deterministic corpus generation via Bun (zero Python)
bun - "$CORPUS_DIR" "$FORCE" <<'EOF'
import { mkdirSync, existsSync, statSync, writeFileSync, openSync, writeSync, ftruncateSync, closeSync } from "node:fs";
import { join } from "node:path";

const corpusDir = process.argv[2];
const force = process.argv[3] === "1";

function need(path: string): boolean {
  if (force) return true;
  try {
    return statSync(path).size === 0;
  } catch {
    return true;
  }
}

// --- 1. blog fixtures ---
const blogMixed = join(corpusDir, "blog-mixed.log");
if (need(blogMixed)) {
  const fd = openSync(blogMixed, "w");
  const lines: string[] = [];
  const levels = ["INFO", "INFO", "INFO", "WARN", "ERROR"];
  const mods = ["auth", "router", "db", "cache", "worker", "tls", "ingest"];
  let n = 0;
  for (let i = 0; i < 100000; i++) {
    const lvl = levels[i % levels.length];
    const mod = mods[i % mods.length];
    const hh = String(Math.floor(i / 3600) % 24).padStart(2, "0");
    const mm = String(Math.floor(i / 60) % 60).padStart(2, "0");
    const ss = String(i % 60).padStart(2, "0");
    const ms = String(i % 1000).padStart(3, "0");
    const id = (i % 17).toString(16).padStart(4, "0");
    const ip = `10.${i % 250}.${(i * 3) % 250}.${(i * 7) % 250}`;
    const uuid = `550e8400-e29b-41d4-a716-${String(100000000000 + (i % 999999)).slice(0, 12)}`;
    const color = lvl === "ERROR" ? "31" : lvl === "WARN" ? "33" : "32";
    const kind = i % 20;
    if (kind === 0) {
      lines.push(`\x1b[1;${color}m[${lvl}]\x1b[0m 2026-12-28T${hh}:${mm}:${ss}.${ms}Z ${mod}: panic at src/handler.rs:${100 + (i % 40)} conn=0x${id} ip=${ip} req=${uuid}\n`);
    } else if (kind === 1) {
      lines.push(`   at ${mod}::process_request (src/${mod}.rs:${20 + (i % 15)}:9)\n`);
    } else if (kind === 2) {
      lines.push(`  File "/srv/app/${mod}.py", line ${50 + (i % 30)}, in handle\n`);
    } else if (kind === 5) {
      lines.push(`{"ts":"2026-12-28T${hh}:${mm}:${ss}.${ms}Z","level":"${lvl}","mod":"${mod}","ip":"${ip}","req":"${uuid}","hex":"0x${id}abcd","msg":"request processed latency=${i % 120}ms"}\n`);
    } else {
      lines.push(`\x1b[${color}m2026-12-28T${hh}:${mm}:${ss}.${ms}Z ${lvl}\x1b[0m [${mod}] req=${uuid} ip=${ip} ptr=0x7fff${id}0000 msg=handled batch=${i % 32} status=${lvl === "ERROR" ? 500 : 200}\n`);
    }
    n++;
    if (lines.length >= 2000) {
      writeSync(fd, lines.join(""));
      lines.length = 0;
    }
  }
  if (lines.length) writeSync(fd, lines.join(""));
  closeSync(fd);
  console.log(`  generated ${blogMixed} (${n} lines)`);
}

const blogAnsi = join(corpusDir, "blog-ansi.log");
if (need(blogAnsi)) {
  const fd = openSync(blogAnsi, "w");
  const chunk: string[] = [];
  let bytes = 0;
  let i = 0;
  while (bytes < 12 * 1024 * 1024) {
    const line = `\x1b[38;5;${(i % 200) + 16}m\x1b[1mINFO\x1b[0m \x1b[2m2026-12-28T12:00:00Z\x1b[0m \x1b[36mworker-${i % 8}\x1b[0m processed \x1b[32mitem=${i}\x1b[0m elapsed=\x1b[33m${i % 50}ms\x1b[0m\n`;
    chunk.push(line);
    bytes += line.length;
    i++;
    if (chunk.length >= 2000) {
      writeSync(fd, chunk.join(""));
      chunk.length = 0;
    }
  }
  if (chunk.length) writeSync(fd, chunk.join(""));
  closeSync(fd);
  console.log(`  generated ${blogAnsi} (~${Math.round(bytes / 1048576)} MiB)`);
}

const blogHashdos = join(corpusDir, "blog-hashdos.log");
if (need(blogHashdos)) {
  const fd = openSync(blogHashdos, "w");
  const chunk: string[] = [];
  for (let i = 0; i < 70000; i++) {
    chunk.push(`ERROR 2026-12-28T00:00:00Z key_${i}_unique_sig_${(i * 2654435761 >>> 0).toString(16)} failed at step ${i}\n`);
    if (chunk.length >= 2000) {
      writeSync(fd, chunk.join(""));
      chunk.length = 0;
    }
  }
  if (chunk.length) writeSync(fd, chunk.join(""));
  closeSync(fd);
  console.log(`  generated ${blogHashdos} (70000 unique keys)`);
}

// --- 2. byq fixtures ---
const byqLarge = join(corpusDir, "byq-large.yml");
if (need(byqLarge)) {
  const fd = openSync(byqLarge, "w");
  const parts: string[] = [];
  for (let d = 0; d < 4; d++) {
    parts.push(`---\n`);
    parts.push(`version: "3.9"\n`);
    parts.push(`x-common: &common_${d}\n  restart: unless-stopped\n  logging:\n    driver: json-file\n    options:\n      max-size: "10m"\n  labels:\n    env: prod\n    shard: "s${d}"\n`);
    parts.push(`services:\n`);
    for (let s = 0; s < 950; s++) {
      parts.push(`  svc_${d}_${s}:\n`);
      parts.push(`    <<: *common_${d}\n`);
      parts.push(`    image: registry.local/svc-${s}:v1.${s % 20}\n`);
      parts.push(`    ports:\n      - "${8000 + s}:8080"\n      - "${9000 + s}:9090"\n`);
      parts.push(`    environment:\n      LOG_LEVEL: info\n      SERVICE_ID: "svc_${d}_${s}"\n      WORKERS: ${(s % 8) + 1}\n      ENABLE_METRICS: true\n`);
      parts.push(`    healthcheck:\n      test: ["CMD", "curl", "-f", "http://127.0.0.1:8080/health"]\n      interval: 30s\n      retries: 3\n`);
      parts.push(`    resources:\n      limits:\n        cpus: "${((s % 4) + 1) * 0.5}"\n        memory: "${128 + (s % 8) * 64}M"\n`);
      parts.push(`    depends_on:\n      - db_${d}\n      - cache_${d}\n`);
      parts.push(`    tags:\n      - backend\n      - team-${s % 10}\n      - tier-${s % 3}\n`);
      if (parts.length >= 2000) {
        writeSync(fd, parts.join(""));
        parts.length = 0;
      }
    }
    parts.push(`  db_${d}:\n    image: postgres:17\n  cache_${d}:\n    image: redis:7\n`);
  }
  if (parts.length) writeSync(fd, parts.join(""));
  closeSync(fd);
  console.log(`  generated ${byqLarge} (${statSync(byqLarge).size} bytes)`);
}

const byqBomb = join(corpusDir, "byq-mergebomb.yml");
if (need(byqBomb)) {
  const lines = [`m0: &m0\n  x: 1\n  y: 2\n`];
  for (let i = 1; i <= 25; i++) {
    lines.push(`m${i}: &m${i}\n  <<: [*m${i - 1}, *m${i - 1}]\n`);
  }
  lines.push(`root:\n  <<: *m25\n`);
  writeFileSync(byqBomb, lines.join(""));
  console.log(`  generated ${byqBomb} (depth 25 merge bomb)`);
}

// --- 3. bxml fixture ---
const bxmlLarge = join(corpusDir, "bxml-large.xml");
if (need(bxmlLarge)) {
  const fd = openSync(bxmlLarge, "w");
  writeSync(fd, `<?xml version="1.0" encoding="UTF-8"?>\n<catalog xmlns="urn:bench:catalog" xmlns:m="urn:bench:meta">\n`);
  const chunk: string[] = [];
  for (let i = 0; i < 70000; i++) {
    chunk.push(`  <item id="${i}" m:tier="${i % 5}" active="true"><name>Widget &amp; Gear #${i}</name><desc><![CDATA[payload <raw> item=${i} & ok]]></desc></item>\n`);
    if (chunk.length >= 2000) {
      writeSync(fd, chunk.join(""));
      chunk.length = 0;
    }
  }
  if (chunk.length) writeSync(fd, chunk.join(""));
  writeSync(fd, `</catalog>\n`);
  closeSync(fd);
  console.log(`  generated ${bxmlLarge} (${statSync(bxmlLarge).size} bytes)`);
}

// --- 4. bpdf fixture (200-page valid PDF with searchable text) ---
const bpdfPath = join(corpusDir, "sample-200p.pdf");
if (need(bpdfPath)) {
  const pages = 200;
  const objects: string[] = [];
  const kids: string[] = [];
  for (let p = 0; p < pages; p++) {
    kids.push(`${4 + p * 2} 0 R`);
  }
  objects.push(`1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n`);
  objects.push(`2 0 obj\n<< /Type /Pages /Kids [ ${kids.join(" ")} ] /Count ${pages} >>\nendobj\n`);
  objects.push(`3 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj\n`);
  for (let p = 0; p < pages; p++) {
    const pageObj = 4 + p * 2;
    const contentObj = 5 + p * 2;
    const lines = [`BT /F1 11 Tf 48 760 Td 14 TL`];
    lines.push(`(Blood Agent Tools Benchmark Page ${p + 1} of ${pages}) Tj T*`);
    for (let l = 0; l < 40; l++) {
      const token = (p === 137 && l === 10) ? "NEEDLE_TOKEN_42" : `entry-${p}-${l}`;
      lines.push(`(Line ${l + 1}: section=${p % 10} metric=${(p * 41 + l) % 1000} marker=${token} status=ok payload=lorem ipsum dolor sit amet) Tj T*`);
    }
    lines.push(`ET`);
    const stream = lines.join("\n");
    objects.push(`${pageObj} 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 3 0 R >> >> /Contents ${contentObj} 0 R >>\nendobj\n`);
    objects.push(`${contentObj} 0 obj\n<< /Length ${Buffer.byteLength(stream)} >>\nstream\n${stream}\nendstream\nendobj\n`);
  }
  let pdf = `%PDF-1.4\n`;
  const offsets: number[] = [0];
  for (const obj of objects) {
    offsets.push(Buffer.byteLength(pdf));
    pdf += obj;
  }
  const xrefOff = Buffer.byteLength(pdf);
  pdf += `xref\n0 ${objects.length + 1}\n`;
  pdf += `0000000000 65535 f \n`;
  for (let i = 1; i < offsets.length; i++) {
    pdf += `${String(offsets[i]).padStart(10, "0")} 00000 n \n`;
  }
  pdf += `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${xrefOff}\n%%EOF\n`;
  writeFileSync(bpdfPath, pdf);
  console.log(`  generated ${bpdfPath} (${statSync(bpdfPath).size} bytes, ${pages} pages)`);
}

// --- 5. bgguf fixture (valid GGUF v3, 2000 KV entries incl 256KB string, 500 tensors, 32 MiB sparse tail) ---
const bggufPath = join(corpusDir, "sample.gguf");
if (need(bggufPath)) {
  const parts: Buffer[] = [];
  const pushU32 = (v: number) => { const b = Buffer.alloc(4); b.writeUInt32LE(v >>> 0, 0); parts.push(b); };
  const pushU64 = (v: bigint) => { const b = Buffer.alloc(8); b.writeBigUInt64LE(v, 0); parts.push(b); };
  const pushStr = (s: string) => { const sb = Buffer.from(s, "utf8"); pushU64(BigInt(sb.length)); parts.push(sb); };

  const KV_COUNT = 2000;
  const TENSOR_COUNT = 500;
  const ALIGN = 32n;

  parts.push(Buffer.from("GGUF"));
  pushU32(3);
  pushU64(BigInt(TENSOR_COUNT));
  pushU64(BigInt(KV_COUNT));

  const fixedKvs: Array<[string, number, string | number]> = [
    ["general.architecture", 8, "llama"],
    ["general.name", 8, "bench-llama-32m"],
    ["general.alignment", 4, 32],
    ["general.file_type", 4, 2],
    ["llama.block_count", 4, 32],
    ["llama.context_length", 4, 32768],
    ["llama.embedding_length", 4, 4096],
    ["llama.attention.head_count", 4, 32],
    ["llama.attention.head_count_kv", 4, 8],
    ["tokenizer.ggml.model", 8, "gpt2"],
    ["tokenizer.ggml.large_vocab_blob", 8, "a".repeat(262144)],
  ];
  for (const [k, t, v] of fixedKvs) {
    pushStr(k);
    pushU32(t);
    if (t === 8) pushStr(v as string);
    else pushU32(v as number);
  }
  for (let i = fixedKvs.length; i < KV_COUNT; i++) {
    pushStr(`bench.kv.entry_${i}`);
    pushU32(4);
    pushU32(i);
  }

  const tensorBytes = 16384n * 4n;
  let offset = 0n;
  for (let t = 0; t < TENSOR_COUNT; t++) {
    pushStr(`blk.${t % 32}.weight_${t}`);
    pushU32(2);
    pushU64(128n);
    pushU64(128n);
    pushU32(0);
    pushU64(offset);
    offset += tensorBytes;
    const rem = offset % ALIGN;
    if (rem !== 0n) offset += ALIGN - rem;
  }

  const header = Buffer.concat(parts);
  const padLen = Number((ALIGN - (BigInt(header.length) % ALIGN)) % ALIGN);
  const dataStart = header.length + padLen;
  const totalSize = dataStart + 32 * 1024 * 1024;
  const fd = openSync(bggufPath, "w");
  writeSync(fd, header);
  if (padLen > 0) writeSync(fd, Buffer.alloc(padLen));
  ftruncateSync(fd, totalSize);
  closeSync(fd);
  console.log(`  generated ${bggufPath} (${totalSize} bytes, ${KV_COUNT} KVs, ${TENSOR_COUNT} tensors)`);
}

// --- 6. bparq fixture (valid Parquet, 100k rows, 10 row groups, SNAPPY + UNCOMPRESSED) ---
const bparqPath = join(corpusDir, "sample.parquet");
if (need(bparqPath)) {
  const CT_STOP = 0, CT_BOOL_TRUE = 1, CT_I32 = 5, CT_I64 = 6, CT_BINARY = 8, CT_LIST = 9, CT_STRUCT = 12;
  const uvarint = (vIn: bigint): number[] => {
    const out: number[] = [];
    let v = vIn;
    while (true) {
      const b = Number(v & 0x7fn);
      v >>= 7n;
      if (v === 0n) { out.push(b); break; }
      out.push(b | 0x80);
    }
    return out;
  };
  const zigzag = (n: bigint): bigint => (n << 1n) ^ (n >> 63n);
  class TWriter {
    buf: number[] = [];
    pushByte(b: number) { this.buf.push(b & 0xff); }
    pushBytes(bs: Uint8Array | Buffer) { for (let i = 0; i < bs.length; i++) this.buf.push(bs[i]); }
    pushUvarint(v: bigint) { this.buf.push(...uvarint(v)); }
    pushField(fid: number, lastId: number, wt: number): number {
      const delta = fid - lastId;
      if (delta > 0 && delta <= 15) this.pushByte((delta << 4) | (wt & 0x0f));
      else { this.pushByte(wt & 0x0f); this.pushUvarint(zigzag(BigInt(fid))); }
      return fid;
    }
    pushList(elemWt: number, count: number) {
      if (count < 15) this.pushByte((count << 4) | (elemWt & 0x0f));
      else { this.pushByte(0xf0 | (elemWt & 0x0f)); this.pushUvarint(BigInt(count)); }
    }
    pushStr(s: string) { const b = Buffer.from(s, "utf8"); this.pushUvarint(BigInt(b.length)); this.pushBytes(b); }
    pushBin(b: Buffer) { this.pushUvarint(BigInt(b.length)); this.pushBytes(b); }
    toBuffer(): Buffer { return Buffer.from(this.buf); }
  }
  function snappyLiteralEncode(raw: Buffer): Buffer {
    const out: number[] = uvarint(BigInt(raw.length));
    let off = 0;
    while (off < raw.length) {
      const n = Math.min(raw.length - off, 65536);
      const lenMinus1 = n - 1;
      if (lenMinus1 < 60) out.push(lenMinus1 << 2);
      else if (lenMinus1 <= 0xff) out.push(60 << 2, lenMinus1 & 0xff);
      else out.push(61 << 2, lenMinus1 & 0xff, (lenMinus1 >> 8) & 0xff);
      for (let i = 0; i < n; i++) out.push(raw[off + i]);
      off += n;
    }
    return Buffer.from(out);
  }

  const ROWS_PER_RG = 10000;
  const NUM_RGS = 10;
  const TOTAL_ROWS = ROWS_PER_RG * NUM_RGS;
  const fileParts: Buffer[] = [Buffer.from("PAR1")];
  let fileOff = 4;

  interface ChunkMeta {
    pt: number; codec: number; name: string; numValues: number;
    dataOff: number; compSize: number; uncompSize: number;
    nullCount: number; minBytes: Buffer; maxBytes: Buffer;
  }
  const allRgs: Array<{ chunks: ChunkMeta[]; totalBytes: number; numRows: number }> = [];

  const writeChunk = (name: string, pt: number, codec: number, numValues: number, raw: Buffer, minB: Buffer, maxB: Buffer): ChunkMeta => {
    const body = codec === 1 ? snappyLiteralEncode(raw) : raw;
    const hw = new TWriter();
    let l = 0;
    l = hw.pushField(1, l, CT_I32); hw.pushUvarint(zigzag(0n));
    l = hw.pushField(2, l, CT_I32); hw.pushUvarint(zigzag(BigInt(raw.length)));
    l = hw.pushField(3, l, CT_I32); hw.pushUvarint(zigzag(BigInt(body.length)));
    l = hw.pushField(5, l, CT_STRUCT);
    let v = 0;
    v = hw.pushField(1, v, CT_I32); hw.pushUvarint(zigzag(BigInt(numValues)));
    v = hw.pushField(2, v, CT_I32); hw.pushUvarint(zigzag(0n));
    v = hw.pushField(3, v, CT_I32); hw.pushUvarint(zigzag(3n));
    v = hw.pushField(4, v, CT_I32); hw.pushUvarint(zigzag(3n));
    hw.pushByte(CT_STOP);
    hw.pushByte(CT_STOP);
    const hdr = hw.toBuffer();
    const dataOff = fileOff;
    fileParts.push(hdr, body);
    fileOff += hdr.length + body.length;
    return {
      pt, codec, name, numValues, dataOff,
      compSize: hdr.length + body.length,
      uncompSize: hdr.length + raw.length,
      nullCount: 0, minBytes: minB, maxBytes: maxB,
    };
  };

  for (let rg = 0; rg < NUM_RGS; rg++) {
    const regBuf = Buffer.alloc(ROWS_PER_RG * 4);
    const amtBuf = Buffer.alloc(ROWS_PER_RG * 8);
    const scrBuf = Buffer.alloc(ROWS_PER_RG * 8);
    const tagParts: Buffer[] = [];
    const tags = ["alpha", "beta", "gamma", "delta"];
    let minAmt = 1n << 60n, maxAmt = -(1n << 60n);
    for (let i = 0; i < ROWS_PER_RG; i++) {
      const gid = rg * ROWS_PER_RG + i;
      regBuf.writeInt32LE((gid % 4) + 1, i * 4);
      const amt = BigInt(((gid * 17) % 1000) - 200);
      if (amt < minAmt) minAmt = amt;
      if (amt > maxAmt) maxAmt = amt;
      amtBuf.writeBigInt64LE(amt, i * 8);
      scrBuf.writeDoubleLE((gid % 100) * 0.25, i * 8);
      const tb = Buffer.from(tags[gid % 4], "utf8");
      const lb = Buffer.alloc(4); lb.writeUInt32LE(tb.length, 0);
      tagParts.push(lb, tb);
    }
    const i32Min = Buffer.alloc(4); i32Min.writeInt32LE(1, 0);
    const i32Max = Buffer.alloc(4); i32Max.writeInt32LE(4, 0);
    const i64Min = Buffer.alloc(8); i64Min.writeBigInt64LE(minAmt, 0);
    const i64Max = Buffer.alloc(8); i64Max.writeBigInt64LE(maxAmt, 0);
    const f64Min = Buffer.alloc(8); f64Min.writeDoubleLE(0.0, 0);
    const f64Max = Buffer.alloc(8); f64Max.writeDoubleLE(24.75, 0);
    const c0 = writeChunk("region", 1, 1, ROWS_PER_RG, regBuf, i32Min, i32Max);
    const c1 = writeChunk("amount", 2, 0, ROWS_PER_RG, amtBuf, i64Min, i64Max);
    const c2 = writeChunk("score", 5, 0, ROWS_PER_RG, scrBuf, f64Min, f64Max);
    const c3 = writeChunk("tag", 6, 1, ROWS_PER_RG, Buffer.concat(tagParts), Buffer.from("alpha"), Buffer.from("gamma"));
    const chunks = [c0, c1, c2, c3];
    allRgs.push({ chunks, totalBytes: chunks.reduce((a, c) => a + c.uncompSize, 0), numRows: ROWS_PER_RG });
  }

  const fw = new TWriter();
  let fl = 0;
  fl = fw.pushField(1, fl, CT_I32); fw.pushUvarint(zigzag(1n));
  fl = fw.pushField(2, fl, CT_LIST);
  fw.pushList(CT_STRUCT, 5);
  let rl = 0;
  rl = fw.pushField(4, rl, CT_BINARY); fw.pushStr("bench");
  rl = fw.pushField(5, rl, CT_I32); fw.pushUvarint(zigzag(4n));
  fw.pushByte(CT_STOP);
  const pushLeaf = (name: string, pt: number, conv?: number) => {
    let sl = 0;
    sl = fw.pushField(1, sl, CT_I32); fw.pushUvarint(zigzag(BigInt(pt)));
    sl = fw.pushField(3, sl, CT_I32); fw.pushUvarint(zigzag(0n));
    sl = fw.pushField(4, sl, CT_BINARY); fw.pushStr(name);
    if (conv !== undefined) { sl = fw.pushField(6, sl, CT_I32); fw.pushUvarint(zigzag(BigInt(conv))); }
    fw.pushByte(CT_STOP);
  };
  pushLeaf("region", 1);
  pushLeaf("amount", 2);
  pushLeaf("score", 5);
  pushLeaf("tag", 6, 0);

  fl = fw.pushField(3, fl, CT_I64); fw.pushUvarint(zigzag(BigInt(TOTAL_ROWS)));
  fl = fw.pushField(4, fl, CT_LIST);
  fw.pushList(CT_STRUCT, allRgs.length);
  for (const rg of allRgs) {
    let rgl = 0;
    rgl = fw.pushField(1, rgl, CT_LIST);
    fw.pushList(CT_STRUCT, rg.chunks.length);
    for (const ch of rg.chunks) {
      let ccl = 0;
      ccl = fw.pushField(2, ccl, CT_I64); fw.pushUvarint(zigzag(BigInt(ch.dataOff)));
      ccl = fw.pushField(3, ccl, CT_STRUCT);
      let cml = 0;
      cml = fw.pushField(1, cml, CT_I32); fw.pushUvarint(zigzag(BigInt(ch.pt)));
      cml = fw.pushField(2, cml, CT_LIST); fw.pushList(CT_I32, 1); fw.pushUvarint(zigzag(0n));
      cml = fw.pushField(3, cml, CT_LIST); fw.pushList(CT_BINARY, 1); fw.pushStr(ch.name);
      cml = fw.pushField(4, cml, CT_I32); fw.pushUvarint(zigzag(BigInt(ch.codec)));
      cml = fw.pushField(5, cml, CT_I64); fw.pushUvarint(zigzag(BigInt(ch.numValues)));
      cml = fw.pushField(6, cml, CT_I64); fw.pushUvarint(zigzag(BigInt(ch.uncompSize)));
      cml = fw.pushField(7, cml, CT_I64); fw.pushUvarint(zigzag(BigInt(ch.compSize)));
      cml = fw.pushField(9, cml, CT_I64); fw.pushUvarint(zigzag(BigInt(ch.dataOff)));
      cml = fw.pushField(12, cml, CT_STRUCT);
      let stl = 0;
      stl = fw.pushField(3, stl, CT_I64); fw.pushUvarint(zigzag(BigInt(ch.nullCount)));
      stl = fw.pushField(5, stl, CT_BINARY); fw.pushBin(ch.maxBytes);
      stl = fw.pushField(6, stl, CT_BINARY); fw.pushBin(ch.minBytes);
      stl = fw.pushField(7, stl, CT_BOOL_TRUE);
      stl = fw.pushField(8, stl, CT_BOOL_TRUE);
      fw.pushByte(CT_STOP);
      fw.pushByte(CT_STOP);
      fw.pushByte(CT_STOP);
    }
    rgl = fw.pushField(2, rgl, CT_I64); fw.pushUvarint(zigzag(BigInt(rg.totalBytes)));
    rgl = fw.pushField(3, rgl, CT_I64); fw.pushUvarint(zigzag(BigInt(rg.numRows)));
    fw.pushByte(CT_STOP);
  }
  fw.pushByte(CT_STOP);
  const footer = fw.toBuffer();
  const footerLen = Buffer.alloc(4); footerLen.writeUInt32LE(footer.length, 0);
  fileParts.push(footer, footerLen, Buffer.from("PAR1"));
  writeFileSync(bparqPath, Buffer.concat(fileParts));
  console.log(`  generated ${bparqPath} (${statSync(bparqPath).size} bytes, ${TOTAL_ROWS} rows, ${NUM_RGS} RGs)`);
}

// --- 7. bmermaid fixtures ---
const bm50 = join(corpusDir, "bmermaid-50.md");
if (need(bm50)) {
  const parts: string[] = ["# Mermaid Benchmark Doc\n\n"];
  for (let i = 0; i < 50; i++) {
    parts.push(`## Diagram ${i + 1}\n\n\`\`\`mermaid\nflowchart LR\n  A${i}[Start ${i}] --> B${i}{Check}\n  B${i} -->|yes| C${i}[Run]\n  B${i} -->|no| D${i}[Skip]\n  C${i} --> E${i}[Done]\n\`\`\`\n\n`);
  }
  writeFileSync(bm50, parts.join(""));
  console.log(`  generated ${bm50} (50 diagrams)`);
}

const bm60 = join(corpusDir, "bmermaid-60.mmd");
if (need(bm60)) {
  const lines = ["flowchart TD"];
  for (let i = 0; i < 60; i++) lines.push(`  N${i}["Node ${i}"]`);
  for (let i = 0; i < 59; i++) {
    lines.push(`  N${i} --> N${i + 1}`);
    if (i % 6 === 0 && i + 4 < 60) lines.push(`  N${i} -->|"branch"| N${i + 4}`);
  }
  writeFileSync(bm60, lines.join("\n") + "\n");
  console.log(`  generated ${bm60} (60 nodes)`);
}

// --- 8. bmap 200-file 13-language repo ---
const bmapRepo = join(corpusDir, "bmap-repo");
if (force || !existsSync(join(bmapRepo, ".gitignore")) || !existsSync(join(bmapRepo, ".git"))) {
  mkdirSync(join(bmapRepo, ".git"), { recursive: true });
  mkdirSync(join(bmapRepo, "src"), { recursive: true });
  mkdirSync(join(bmapRepo, "target"), { recursive: true });
  writeFileSync(join(bmapRepo, ".gitignore"), "target/\n*.ignored\n");
  writeFileSync(join(bmapRepo, "target", "ignored.rs"), "pub fn ignored() {}\n");
  const templates: Array<[string, (i: number) => string]> = [
    ["rs", (i) => `/* block comment ${i} */\npub struct Svc${i} { pub id: u64 }\nimpl Svc${i} {\n    pub fn run(&self) -> u64 {\n        let s = r#"raw { fn fake() {} }"#;\n        let _ = s;\n        self.id\n    }\n}\n`],
    ["ts", (i) => `/* comment */\nexport interface Cfg${i} { id: number; }\nexport class Mod${i} {\n  public run(x: number): number { return x + ${i}; }\n}\nexport function helper${i}(a: string): string { return a; }\n`],
    ["js", (i) => `export function fn${i}(x) {\n  /* fn fake() {} */\n  return x * 2;\n}\nexport class Box${i} { get() { return ${i}; } }\n`],
    ["kt", (i) => `package bench\n/* block */\nclass Svc${i}(val id: Int) {\n    fun run(): Int = id\n}\nfun top${i}(): Unit {}\n`],
    ["dart", (i) => `class Widget${i} {\n  final int id;\n  Widget${i}(this.id);\n  int build() => id;\n}\nvoid helper${i}() {}\n`],
    ["py", (i) => `class Worker${i}:\n    def run(self, x):\n        '''def fake(): pass'''\n        return x + ${i}\n\ndef compute_${i}(n: int) -> int:\n    return n\n`],
    ["go", (i) => `package bench\ntype Handler${i} struct { ID int }\nfunc (h *Handler${i}) Serve() int { return h.ID }\nfunc New${i}() *Handler${i} { return &Handler${i}{} }\n`],
    ["c", (i) => `/* block */\nstruct node_${i} { int v; };\nstatic int helper_${i}(int x) { return x + ${i}; }\nint api_${i}(int x) { return helper_${i}(x); }\n`],
    ["cpp", (i) => `namespace bench {\nclass Engine${i} {\npublic:\n    int tick(int dt) { return dt + ${i}; }\n};\n}\n`],
    ["sh", (i) => `#!/bin/sh\nrun_${i}() {\n  echo "ok ${i}"\n}\n`],
    ["blood", (i) => `namespace bench\npub struct Item${i} { pub val: i64 }\npub fn process_${i}(x: i64) -> i64 {\n    x + ${i}\n}\n`],
    ["sql", (i) => `CREATE TABLE tbl_${i} (id INTEGER PRIMARY KEY, name TEXT);\nCREATE INDEX idx_${i}_name ON tbl_${i}(name);\n`],
    ["md", (i) => `# Module ${i}\n\n## Overview\n\nDocs for module ${i}.\n\n### Usage\n\nRun it.\n`],
  ];
  for (let i = 0; i < 200; i++) {
    const [ext, fn] = templates[i % templates.length];
    const dir = join(bmapRepo, "src", `pkg_${i % 10}`);
    mkdirSync(dir, { recursive: true });
    writeFileSync(join(dir, `mod_${i}.${ext}`), fn(i));
  }
  console.log(`  generated ${bmapRepo} (200 files across 13 languages)`);
}

// --- 11. bdiff 50k-line files ---
const diffOld = join(corpusDir, "diff-old.txt");
const diffNew = join(corpusDir, "diff-new.txt");
if (need(diffOld) || need(diffNew)) {
  const oldLines: string[] = [];
  const newLines: string[] = [];
  for (let i = 0; i < 50000; i++) {
    const base = `line_${String(i).padStart(6, "0")} section=${i % 25} metric=${(i * 31) % 997} payload=steady_state_record_${i % 100}\n`;
    oldLines.push(base);
    if (i % 400 === 17) {
      newLines.push(`line_${String(i).padStart(6, "0")} section=${i % 25} metric=${(i * 37) % 997} payload=updated_record_${i % 100}\n`);
    } else if (i % 900 === 43) {
      newLines.push(base);
      newLines.push(`inserted_after_${i} audit_tag=wave3\n`);
    } else if (i % 1100 !== 7) {
      newLines.push(base);
    }
  }
  writeFileSync(diffOld, oldLines.join(""));
  writeFileSync(diffNew, newLines.join(""));
  console.log(`  generated ${diffOld} & ${diffNew} (50000 lines)`);
}

// --- 12. blog diagnostics fixture (Cargo JSON compiler diagnostics) ---
const cargoDiag = join(corpusDir, "cargo-diag.ndjson");
if (need(cargoDiag)) {
  const lines: string[] = [];
  const codes = ["E0308", "E0425", "E0599", "dead_code", "unused_variables"];
  for (let i = 0; i < 2000; i++) {
    if (i % 4 === 0) {
      lines.push(JSON.stringify({ reason: "compiler-artifact", package_id: `crate_${i % 10} 0.1.0`, target: { name: `mod_${i % 10}` } }) + "\n");
      continue;
    }
    const code = codes[i % codes.length];
    const level = code.startsWith("E") ? "error" : "warning";
    lines.push(JSON.stringify({
      reason: "compiler-message",
      message: {
        message: level === "error" ? `mismatched types in module_${i % 12}` : `unused item helper_${i % 15}`,
        code: { code },
        level,
        spans: [{ file_name: `src/mod_${i % 12}.rs`, line_start: 10 + (i % 90), column_start: 5, is_primary: true, label: "expected u64" }],
        children: [{ level: "help", message: "consider converting value" }],
      },
    }) + "\n");
  }
  writeFileSync(cargoDiag, lines.join(""));
  console.log(`  generated ${cargoDiag} (2000 diagnostic records)`);
}

// --- 13. bimg pure SVG 1.1 fixture ---
const sampleSvg = join(corpusDir, "sample.svg");
if (need(sampleSvg)) {
  const shapes: string[] = [
    `<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">`,
    `  <rect x="0" y="0" width="512" height="512" fill="#0f172a"/>`,
    `  <g transform="translate(16,16)">`,
  ];
  for (let i = 0; i < 24; i++) {
    const x = (i % 6) * 76 + 8;
    const y = Math.floor(i / 6) * 116 + 8;
    const fill = i % 2 === 0 ? "#38bdf8" : "#f59e0b";
    shapes.push(`    <rect x="${x}" y="${y}" width="60" height="44" rx="6" fill="${fill}" fill-opacity="0.85"/>`);
    shapes.push(`    <circle cx="${x + 30}" cy="${y + 74}" r="18" fill="#22c55e" stroke="#e2e8f0" stroke-width="2"/>`);
  }
  shapes.push(`    <path d="M 16 460 L 140 420 Q 240 480 340 430 L 464 460" fill="none" stroke="#f8fafc" stroke-width="4"/>`);
  shapes.push(`  </g>`);
  shapes.push(`</svg>\n`);
  writeFileSync(sampleSvg, shapes.join("\n"));
  console.log(`  generated ${sampleSvg} (${statSync(sampleSvg).size} bytes)`);
}

// --- 14. byq services fixture (200-service Compose YAML) ---
const composeSvc = join(corpusDir, "compose-services.yml");
if (need(composeSvc)) {
  const out: string[] = ["services:\n", "  postgres:\n    image: postgres:17\n    ports:\n      - \"5432:5432\"\n", "  redis:\n    image: redis:7\n    ports:\n      - \"6379:6379\"\n"];
  for (let i = 0; i < 200; i++) {
    out.push(`  app_${i}:\n`);
    out.push(`    image: ghcr.io/org/app-${i % 10}:1.${i % 20}\n`);
    out.push(`    ports:\n      - "127.0.0.1:${10000 + i}:8080"\n`);
    out.push(`    depends_on:\n      - postgres\n      - redis\n`);
    out.push(`    volumes:\n      - ./data/app_${i}:/var/lib/app:ro\n`);
    out.push(`    environment:\n      APP_ENV: prod\n      APP_TOKEN: COMPOSE_BENCH_CANARY_${i}\n      WORKERS: "${(i % 4) + 1}"\n`);
  }
  writeFileSync(composeSvc, out.join(""));
  console.log(`  generated ${composeSvc} (202 services)`);
}

// --- 15. benv fixtures (.env + .env.example) ---
const sampleEnv = join(corpusDir, "sample.env");
const sampleEnvEx = join(corpusDir, "sample.env.example");
if (need(sampleEnv) || need(sampleEnvEx)) {
  const envLines: string[] = ["# Synthetic benchmark environment\n"];
  const tplLines: string[] = ["# Synthetic benchmark template\n"];
  for (let i = 0; i < 200; i++) {
    const kind = i % 5;
    if (kind === 0) {
      envLines.push(`SVC_${i}_PORT=${8000 + i}\n`);
      tplLines.push(`SVC_${i}_PORT=8080\n`);
    } else if (kind === 1) {
      envLines.push(`SVC_${i}_DEBUG=${i % 2 === 0 ? "true" : "false"}\n`);
      tplLines.push(`SVC_${i}_DEBUG=false\n`);
    } else if (kind === 2) {
      envLines.push(`SVC_${i}_URL=https://svc${i}.example.com/api\n`);
      tplLines.push(`SVC_${i}_URL=https://example.com/api\n`);
    } else if (kind === 3) {
      envLines.push(`SVC_${i}_WORKERS=${(i % 8) + 1}\n`);
      tplLines.push(`SVC_${i}_WORKERS=4\n`);
    } else {
      envLines.push(`SVC_${i}_TOKEN=opaque_bench_token_${i}\n`);
      tplLines.push(`SVC_${i}_TOKEN=CHANGEME\n`);
    }
  }
  writeFileSync(sampleEnv, envLines.join(""));
  writeFileSync(sampleEnvEx, tplLines.join(""));
  console.log(`  generated ${sampleEnv} & ${sampleEnvEx} (200 keys)`);
}

// --- 16. bdoc Markdown fixture (150 headings + 20 tables) ---
const sampleDoc = join(corpusDir, "sample-doc.md");
if (need(sampleDoc)) {
  const md: string[] = ["# Architecture Reference\n\nOverview of system modules.\n\n"];
  for (let s = 1; s <= 30; s++) {
    md.push(`## Section ${s}: Subsystem ${s}\n\nSummary text for subsystem ${s}.\n\n`);
    for (let sub = 1; sub <= 4; sub++) {
      md.push(`### Subsystem ${s}.${sub} Details\n\nDetail paragraph for ${s}.${sub} with \`code_token_${s}_${sub}\`.\n\n`);
    }
    if (s <= 20) {
      md.push(`| Metric | Baseline | Target | Status |\n| :--- | ---: | ---: | :---: |\n`);
      for (let r = 0; r < 8; r++) {
        md.push(`| metric_${s}_${r} | ${100 + r * 5} | ${80 + r * 4} | ok |\n`);
      }
      md.push("\n");
    }
  }
  writeFileSync(sampleDoc, md.join(""));
  console.log(`  generated ${sampleDoc} (151 headings, 20 tables)`);
}
EOF

# 9. bimg fixtures (2048x2048 PNG, JPEG, BMP, QOI)
IMG_DIR="$CORPUS_DIR/img"
if need_file "$IMG_DIR/sample-2048.png"; then
  magick -size 2048x2048 plasma:fractal "$IMG_DIR/sample-2048.png"
  echo "  generated $IMG_DIR/sample-2048.png"
fi
if need_file "$IMG_DIR/sample-2048.jpg"; then
  magick "$IMG_DIR/sample-2048.png" -quality 90 "$IMG_DIR/sample-2048.jpg"
  echo "  generated $IMG_DIR/sample-2048.jpg"
fi
if need_file "$IMG_DIR/sample-2048.bmp"; then
  magick "$IMG_DIR/sample-2048.png" "$IMG_DIR/sample-2048.bmp"
  echo "  generated $IMG_DIR/sample-2048.bmp"
fi
if need_file "$IMG_DIR/sample-2048.qoi"; then
  "$ORACLE_BIN/bimg" convert "$IMG_DIR/sample-2048.png" -o "$IMG_DIR/sample-2048.qoi" >/dev/null
  echo "  generated $IMG_DIR/sample-2048.qoi"
fi

# 10. bgit synthetic repo (1000 tracked files, 100 commits, 2 linked worktrees, dirty state)
GIT_REPO="$CORPUS_DIR/git-repo"
if [ "$FORCE" = "1" ] || [ ! -d "$GIT_REPO/.git" ]; then
  rm -rf "$GIT_REPO" "$CORPUS_DIR/git-wt-1" "$CORPUS_DIR/git-wt-2"
  mkdir -p "$GIT_REPO"
  git -C "$GIT_REPO" init -b main >/dev/null
  git -C "$GIT_REPO" config user.name "bench"
  git -C "$GIT_REPO" config user.email "bench@localhost"
  i=0
  while [ "$i" -lt 1000 ]; do
    d="$GIT_REPO/dir_$((i % 20))"
    mkdir -p "$d"
    printf 'file %d content line\n' "$i" > "$d/file_${i}.txt"
    i=$((i + 1))
  done
  git -C "$GIT_REPO" add -A
  git -C "$GIT_REPO" commit -q -m "init 1000 files"
  c=1
  while [ "$c" -lt 100 ]; do
    printf 'commit %d\n' "$c" >> "$GIT_REPO/dir_$((c % 20))/file_${c}.txt"
    git -C "$GIT_REPO" add "dir_$((c % 20))/file_${c}.txt"
    git -C "$GIT_REPO" commit -q -m "update $c"
    c=$((c + 1))
  done
  git -C "$GIT_REPO" worktree add -q -b wt-1 "$CORPUS_DIR/git-wt-1" HEAD
  git -C "$GIT_REPO" worktree add -q -b wt-2 "$CORPUS_DIR/git-wt-2" HEAD
  printf 'staged change\n' > "$GIT_REPO/staged.txt"
  git -C "$GIT_REPO" add staged.txt
  printf 'unstaged edit\n' >> "$GIT_REPO/dir_0/file_0.txt"
  printf 'untracked file\n' > "$GIT_REPO/untracked.txt"
  echo "  generated $GIT_REPO (1000 files, 100 commits, 2 worktrees)"
fi

# 17. bsql 50k-row SQLite 3 database
BENCH_DB="$CORPUS_DIR/bench.db"
# Versioned fixture definition: an existing bench.db is reused ONLY if its schema + content
# fingerprint matches an in-memory build of this exact generator SQL (v2); otherwise regenerate.
BENCH_DB_SQL="CREATE TABLE items (id INTEGER PRIMARY KEY, name TEXT NOT NULL, score REAL NOT NULL, region INTEGER NOT NULL);
WITH RECURSIVE cnt(x) AS (SELECT 1 UNION ALL SELECT x + 1 FROM cnt WHERE x < 50000)
INSERT INTO items(id, name, score, region)
SELECT x, 'item_' || x, (x % 100) * 0.5, (x % 4) + 1 FROM cnt;"
BENCH_DB_FP_SQL="SELECT 'v2|' || (SELECT group_concat(type || ':' || name || ':' || ifnull(sql, ''), ';') FROM sqlite_master) || '|' || COUNT(*) || '|' || SUM(id) || '|' || SUM(region) || '|' || printf('%.3f', SUM(score)) || '|' || MIN(name) || '|' || MAX(name) || '|' || (SELECT score || ',' || region FROM items WHERE id = 1) FROM items;"
BENCH_DB_WANT=$(printf '%s\n%s\n' "$BENCH_DB_SQL" "$BENCH_DB_FP_SQL" | sqlite3 :memory:)
BENCH_DB_HAVE=""
if [ -s "$BENCH_DB" ]; then
  BENCH_DB_HAVE=$(sqlite3 "$BENCH_DB" "$BENCH_DB_FP_SQL" 2>/dev/null || true)
fi
if [ "$FORCE" = "1" ] || [ "$BENCH_DB_HAVE" != "$BENCH_DB_WANT" ]; then
  rm -f "$BENCH_DB" "$BENCH_DB-wal" "$BENCH_DB-shm" "$BENCH_DB-journal"
  printf '%s\n' "$BENCH_DB_SQL" | sqlite3 "$BENCH_DB"
  if [ "$(sqlite3 "$BENCH_DB" "$BENCH_DB_FP_SQL")" != "$BENCH_DB_WANT" ]; then
    echo "[gen-corpus] ERROR: regenerated bench.db fingerprint mismatch" >&2
    exit 1
  fi
  echo "  generated $BENCH_DB (50000 rows, fixture v2)"
fi

# 18. barc 500-entry deterministic .tar.gz archive
SAMPLE_TGZ="$CORPUS_DIR/sample.tar.gz"
if need_file "$SAMPLE_TGZ"; then
  ARC_STAGE=$(mktemp -d)
  i=0
  while [ "$i" -lt 500 ]; do
    sub="$ARC_STAGE/pkg_$((i % 10))"
    mkdir -p "$sub"
    printf 'archive entry %d payload line for barc benchmark\n' "$i" > "$sub/entry_${i}.txt"
    i=$((i + 1))
  done
  tar --sort=name --mtime='UTC 2026-01-01' --owner=0 --group=0 --numeric-owner -czf "$SAMPLE_TGZ" -C "$ARC_STAGE" .
  rm -rf "$ARC_STAGE"
  echo "  generated $SAMPLE_TGZ (500 entries)"
fi

CORPUS_SHA=$(sh "$SCRIPT_DIR/corpus-hash.sh" "$CORPUS_DIR")
echo "[gen-corpus] done (corpus_sha256=$CORPUS_SHA)"
