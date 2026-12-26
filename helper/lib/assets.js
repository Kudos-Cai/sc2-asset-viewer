'use strict';

const fs = require('fs');
const path = require('path');
const zlib = require('zlib');
const { spawnSync } = require('child_process');
const { Storage } = require('@jamiephan/casclib');
const M3Parser = require('mdx-m3-viewer/dist/cjs/parsers/m3').default;
const { normPath } = require('./catalog');

const HELPER_DIR = path.resolve(__dirname, '..');
const TEXCONV = path.join(HELPER_DIR, 'bin', 'texconv.exe');
const M3TOGLB = path.join(HELPER_DIR, 'bin', 'm3-to-glb.exe');


const IMA_STEP_TABLE = [
  7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45,
  50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230,
  253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963,
  1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327,
  3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442,
  11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794,
  32767,
];
const IMA_INDEX_TABLE = [-1, -1, -1, -1, 2, 4, 6, 8, -1, -1, -1, -1, 2, 4, 6, 8];

function decodeImaAdpcmWav(buf) {
  if (!buf || buf.length < 32) return null;
  if (buf.toString('ascii', 0, 4) !== 'RIFF' || buf.toString('ascii', 8, 12) !== 'WAVE') return null;
  let off = 12;
  let fmt = null;
  let dataOff = -1;
  let dataLen = 0;
  while (off + 8 <= buf.length) {
    const id = buf.toString('ascii', off, off + 4);
    const size = buf.readUInt32LE(off + 4);
    const body = off + 8;
    if (id === 'fmt ') {
      fmt = {
        format: buf.readUInt16LE(body),
        channels: buf.readUInt16LE(body + 2),
        rate: buf.readUInt32LE(body + 4),
        blockAlign: buf.readUInt16LE(body + 12),
        bits: buf.readUInt16LE(body + 14),
        samplesPerBlock: size >= 20 ? buf.readUInt16LE(body + 18) : 0,
      };
    } else if (id === 'data') {
      dataOff = body;
      dataLen = Math.min(size, buf.length - body);
    }
    off = body + size + (size & 1);
  }
  if (!fmt || fmt.format !== 0x11 || dataOff < 0) return null; // 0x11 = IMA ADPCM
  const channels = fmt.channels;
  const blockAlign = fmt.blockAlign;
  const blockCount = Math.ceil(dataLen / blockAlign);
  const samplesPerBlock = fmt.samplesPerBlock || ((blockAlign - 4 * channels) * 2 / channels + 1);
  const totalSamples = Math.min(blockCount * samplesPerBlock, (dataLen / blockAlign | 0) * samplesPerBlock + 1024);
  const out = Buffer.alloc(totalSamples * channels * 2);
  let outPos = 0;
  for (let b = 0; b < blockCount; b++) {
    const block = dataOff + b * blockAlign;
    if (block + 4 * channels > buf.length) break;
    let pos = block;
    const state = [];
    for (let ch = 0; ch < channels; ch++) {
      let pred = buf.readInt16LE(pos); pos += 2;
      let idx = buf.readUInt8(pos); pos += 1;
      pos += 1; // reserved
      idx = Math.max(0, Math.min(88, idx));
      state.push({ pred, idx });
      const v = Math.max(-32768, Math.min(32767, pred));
      out.writeInt16LE(v, outPos); outPos += 2;
    }
    const dataBytes = blockAlign - 4 * channels;
    for (let i = 0; i < dataBytes; i++) {
      const byte = buf.readUInt8(pos + i);
      for (let nib = 0; nib < 2; nib++) {
        for (let ch = 0; ch < channels; ch++) {
          // IMA nibbles are interleaved per channel: low nibble first.
          const n = nib === 0 ? (byte & 0x0f) : ((byte >> 4) & 0x0f);
          const st = state[ch];
          const step = IMA_STEP_TABLE[st.idx];
          let diff = step >> 3;
          if (n & 1) diff += step >> 2;
          if (n & 2) diff += step >> 1;
          if (n & 4) diff += step;
          st.pred += (n & 8) ? -diff : diff;
          st.pred = Math.max(-32768, Math.min(32767, st.pred));
          st.idx += IMA_INDEX_TABLE[n & 7];
          st.idx = Math.max(0, Math.min(88, st.idx));
          out.writeInt16LE(st.pred, outPos + ch * 2);
          if (ch === channels - 1) outPos += channels * 2;
        }
      }
    }
  }
  const pcm = Buffer.alloc(44 + outPos);
  pcm.write('RIFF', 0, 'ascii');
  pcm.writeUInt32LE(36 + outPos, 4);
  pcm.write('WAVE', 8, 'ascii');
  pcm.write('fmt ', 12, 'ascii');
  pcm.writeUInt32LE(16, 16);
  pcm.writeUInt16LE(1, 20);
  pcm.writeUInt16LE(channels, 22);
  pcm.writeUInt32LE(fmt.rate, 24);
  pcm.writeUInt32LE(fmt.rate * channels * 2, 28);
  pcm.writeUInt16LE(channels * 2, 32);
  pcm.writeUInt16LE(16, 34);
  pcm.write('data', 36, 'ascii');
  pcm.writeUInt32LE(outPos, 40);
  out.copy(pcm, 44, 0, outPos);
  return pcm;
}

function clearDir(dir) {
  fs.rmSync(dir, { recursive: true, force: true });
  fs.mkdirSync(dir, { recursive: true });
}

function safeName(name) {
  return String(name).replace(/[^A-Za-z0-9._-]+/g, '_').slice(0, 120) || 'file';
}

function extractOne(storage, cascPath, destDir, fileName) {
  fs.mkdirSync(destDir, { recursive: true });
  const out = path.join(destDir, fileName || safeName(normPath(cascPath).split('/').pop()));
  try {
    storage.extractFile(cascPath, out);
    return out;
  } catch (e) {
    return null;
  }
}

function convertDdsToPng(ddsFiles, pngDir) {
  fs.mkdirSync(pngDir, { recursive: true });
  const batches = [];
  for (let i = 0; i < ddsFiles.length; i += 20) batches.push(ddsFiles.slice(i, i + 20));
  const ok = [];
  for (const batch of batches) {
    const args = ['-nologo', '-y', '-ft', 'png', '-o', pngDir, ...batch];
    const r = spawnSync(TEXCONV, args, { encoding: 'utf8', windowsHide: true });
    for (const f of batch) {
      const base = path.basename(f).replace(/\.[^.]+$/, '');
      const png = path.join(pngDir, base + '.png');
      if (fs.existsSync(png)) ok.push(png);
    }
    if (r.status !== 0) {
      // texconv reports per-file errors; keep any files that did convert
    }
  }
  return ok;
}

function runConverter(m3File, pngDir, outGlb, animFiles) {
  const args = [m3File, '-t', pngDir, '--max-tex-size', '1024', '-o', outGlb];
  for (const a of animFiles) args.push('-a', a);
  const r = spawnSync(M3TOGLB, args, { encoding: 'utf8', windowsHide: true });
  return { status: r.status, stderr: (r.stderr || '') + (r.stdout || '') };
}

// ---------------------------------------------------------------- PNG helpers

function pngChunk(type, data) {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length, 0);
  const body = Buffer.concat([Buffer.from(type, 'ascii'), data]);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(zlib.crc32(body) >>> 0, 0);
  return Buffer.concat([len, body, crc]);
}

function paethPredictor(a, b, c) {
  const p = a + b - c;
  const pa = Math.abs(p - a);
  const pb = Math.abs(p - b);
  const pc = Math.abs(p - c);
  if (pa <= pb && pa <= pc) return a;
  return pb <= pc ? b : c;
}

/**
 * SC2 stores normal maps in the DXT5nm packing (X in alpha, Y in green).
 * texconv turns that into a PNG with R=255, G=Y, B=0, A=X, which the shader
 * cannot use directly. Rebuild a standard tangent-space RGB normal map the
 * same way m3-to-glb does for its embedded textures:
 *   R = X, G = Y, B = sqrt(1 - X² - Y²), A = 255.
 * Textures that aren't packed (R varies / B set) are left untouched.
 */
function unpackPackedNormalPng(file) {
  const buf = fs.readFileSync(file);
  if (buf.length < 8 || buf.readUInt32BE(0) !== 0x89504e47) return false;
  let off = 8;
  let width = 0;
  let height = 0;
  let bitDepth = 0;
  let colorType = -1;
  let interlace = 0;
  const idat = [];
  while (off + 12 <= buf.length) {
    const len = buf.readUInt32BE(off);
    const type = buf.toString('ascii', off + 4, off + 8);
    const body = off + 8;
    if (type === 'IHDR') {
      width = buf.readUInt32BE(body);
      height = buf.readUInt32BE(body + 4);
      bitDepth = buf[body + 8];
      colorType = buf[body + 9];
      interlace = buf[body + 12];
    } else if (type === 'IDAT') {
      idat.push(buf.subarray(body, body + len));
    } else if (type === 'IEND') {
      break;
    }
    off = body + len + 4;
  }
  // texconv writes 8-bit non-interlaced RGBA (or RGB) PNGs.
  if (bitDepth !== 8 || interlace !== 0 || (colorType !== 6 && colorType !== 2) || !width || !height) return false;
  const channels = colorType === 6 ? 4 : 3;
  const raw = zlib.inflateSync(Buffer.concat(idat));
  const stride = width * channels;
  if (raw.length < height * (stride + 1)) return false;
  const px = Buffer.alloc(height * stride);
  for (let y = 0; y < height; y++) {
    const filter = raw[y * (stride + 1)];
    const src = y * (stride + 1) + 1;
    const dst = y * stride;
    const prev = y > 0 ? dst - stride : -1;
    for (let x = 0; x < stride; x++) {
      const v = raw[src + x];
      const a = x >= channels ? px[dst + x - channels] : 0;
      const b = prev >= 0 ? px[prev + x] : 0;
      const c = prev >= 0 && x >= channels ? px[prev + x - channels] : 0;
      let out;
      switch (filter) {
        case 0: out = v; break;
        case 1: out = v + a; break;
        case 2: out = v + b; break;
        case 3: out = v + ((a + b) >> 1); break;
        case 4: out = v + paethPredictor(a, b, c); break;
        default: return false;
      }
      px[dst + x] = out & 0xff;
    }
  }

  // Detect the packing on a sample: R fixed at 255, B fixed at 0, X varying in A.
  let bad = 0;
  let minA = 255;
  let maxA = 0;
  const step = Math.max(1, Math.floor((width * height) / 4096));
  for (let i = 0; i < width * height; i += step) {
    const p = i * channels;
    if (px[p] < 250 || px[p + 2] > 5) bad++;
    if (channels === 4) {
      minA = Math.min(minA, px[p + 3]);
      maxA = Math.max(maxA, px[p + 3]);
    }
  }
  if (bad > 0 || channels !== 4 || maxA - minA < 8) return false;

  for (let i = 0; i < width * height; i++) {
    const p = i * channels;
    const nx = (px[p + 3] / 255) * 2 - 1;
    const ny = (px[p + 1] / 255) * 2 - 1;
    const nz = Math.sqrt(Math.max(0, 1 - nx * nx - ny * ny));
    px[p] = px[p + 3];
    px[p + 2] = Math.round((nz * 0.5 + 0.5) * 255);
    px[p + 3] = 255;
  }

  const rows = Buffer.alloc(height * (stride + 1));
  for (let y = 0; y < height; y++) {
    rows[y * (stride + 1)] = 0;
    px.copy(rows, y * (stride + 1) + 1, y * stride, (y + 1) * stride);
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8;
  ihdr[9] = 6;
  const png = Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    pngChunk('IHDR', ihdr),
    pngChunk('IDAT', zlib.deflateSync(rows, { level: 6 })),
    pngChunk('IEND', Buffer.alloc(0)),
  ]);
  fs.writeFileSync(file, png);
  return true;
}

/**
 * m3-to-glb builds glTF inverseBindMatrices from each bone's init/rest TRS.
 * SC2 meshes are actually bound to the skeleton stored in the M3's
 * `absoluteInverseBoneRestPositions` table, which differs from the rest pose
 * on most bones (Spine02 down). Skinning the converted model with the
 * computed matrices bends the character over (the "hunched marine" bug), so
 * overwrite the accessor with the M3 table converted to glTF space:
 *   IBM_gltf = absInv_m3 * R(-90° about X)^-1
 * (m3-to-glb bakes that same R into vertices and root bones).
 */
function patchInverseBindMatrices(glbPath, m3File) {
  const parser = new M3Parser.Model();
  parser.load(fs.readFileSync(m3File));
  const mm = parser.model;
  const abs = mm.absoluteInverseBoneRestPositions && mm.absoluteInverseBoneRestPositions.get
    ? mm.absoluteInverseBoneRestPositions.get() : null;
  const bones = mm.bones && mm.bones.get ? mm.bones.get() : null;
  if (!abs || !bones || !abs.length || abs.length < bones.length) return false;
  const boneIndex = new Map();
  bones.forEach((b, i) => {
    const name = b.name && b.name.get ? b.name.get() : '';
    if (name && !boneIndex.has(name)) boneIndex.set(name, i);
  });

  const glb = fs.readFileSync(glbPath);
  if (glb.length < 20 || glb.readUInt32LE(0) !== 0x46546c67) return false;
  let off = 12;
  let json = null;
  let binOff = -1;
  while (off + 8 <= glb.length) {
    const len = glb.readUInt32LE(off);
    const type = glb.readUInt32LE(off + 4);
    const dataOff = off + 8;
    if (type === 0x4e4f534a) json = JSON.parse(glb.toString('utf8', dataOff, dataOff + len));
    else if (type === 0x004e4942) binOff = dataOff;
    off = dataOff + len;
  }
  if (!json || binOff < 0) return false;

  let patched = 0;
  for (const skin of json.skins || []) {
    if (!skin || skin.inverseBindMatrices === undefined) continue;
    const acc = json.accessors[skin.inverseBindMatrices];
    if (!acc || acc.componentType !== 5126 || acc.type !== 'MAT4') continue;
    const bv = json.bufferViews[acc.bufferView];
    if (!bv) continue;
    const stride = bv.byteStride || 64;
    const base = binOff + (bv.byteOffset || 0) + (acc.byteOffset || 0);
    const count = Math.min(acc.count, (skin.joints || []).length);
    for (let k = 0; k < count; k++) {
      const node = json.nodes && json.nodes[skin.joints[k]];
      const name = node && node.name;
      const bi = name !== undefined ? boneIndex.get(name) : undefined;
      if (bi === undefined) continue;
      const raw = abs[bi];
      // raw is column-major; a(r, j) is the row-major absInv[r][j].
      const a = (r, j) => raw[j * 4 + r];
      const pos = base + k * stride;
      for (let r = 0; r < 4; r++) {
        const row = [a(r, 0), a(r, 2), -a(r, 1), a(r, 3)]; // row r of absInv * R^-1
        for (let c = 0; c < 4; c++) glb.writeFloatLE(row[c], pos + (c * 4 + r) * 4);
      }
      patched++;
    }
  }
  if (patched > 0) fs.writeFileSync(glbPath, glb);
  return patched > 0;
}

/**
 * Material metadata that glTF can't carry over from the converter:
 * - teamColor: SC2 only blends the team colour where the diffuse layer keeps
 *   its alpha (colorChannelSetting != 0, i.e. "RGBA"). Layers set to "RGB"
 *   (colorChannelSetting == 0) ignore the alpha channel — the Siege Tank's
 *   treads texture has an almost empty alpha and must not be team coloured.
 * - uvScroll: layers whose uvOffset track is animated (tank treads scroll
 *   during Walk). Returned as { animName: { materialName: [du, dv] } } in
 *   UV units per second. glTF material names are "material_<M3 material idx>".
 */
function m3MaterialInfo(m3File) {
  const parser = new M3Parser.Model();
  parser.load(fs.readFileSync(m3File));
  const mm = parser.model;
  const get = (x) => (Array.isArray(x) ? x : (x && typeof x.get === 'function' ? x.get() : x));
  const str = (r) => {
    if (r == null) return '';
    if (typeof r === 'string') return r;
    const t = r.index && r.index[r.id];
    return t && typeof t.entries === 'string' ? t.entries : '';
  };
  const mats = get(mm.materials && mm.materials[0]) || [];
  const stcs = get(mm.stc) || [];
  const trackRefs = new Map(); // animId -> [{ name, stc, type, idx }]
  for (const stc of stcs) {
    const name = str(stc.name);
    const ids = get(stc.animIds) || [];
    const refs = get(stc.animRefs) || [];
    for (let i = 0; i < ids.length; i++) {
      const r = refs[i] >>> 0;
      const list = trackRefs.get(ids[i]) || [];
      list.push({ name, stc, type: (r >>> 16) & 0xffff, idx: r & 0xffff });
      trackRefs.set(ids[i], list);
    }
  }
  const materials = {};
  const uvScroll = {};
  mats.forEach((mt, matIdx) => {
    const matName = 'material_' + matIdx;
    const dlRef = mt.diffuseLayer;
    const dl = dlRef && dlRef.entries ? (get(dlRef) || [])[0] : null;
    materials[matName] = {
      teamColor: dl ? Number(dl.colorChannelSetting || 0) !== 0 : true,
      // M3 blend: 0 opaque, 1 alpha, 2/3 additive, 4/5 multiply — effects need
      // additive / alpha blending instead of the lit team-colour shader.
      blend: Number(mt.blendMode || 0),
      emissive: Number(mt.emisMult || 1),
    };
    const uvId = dl && dl.uvOffset ? dl.uvOffset.animId : 0;
    if (!uvId) return;
    for (const tr of trackRefs.get(uvId) || []) {
      const blocks = get(tr.stc.sd[tr.type]);
      const blk = blocks && blocks[tr.idx];
      if (!blk) continue;
      const frames = get(blk.keys) || [];
      const vals = get(blk.values) || [];
      if (frames.length < 2 || vals.length < 2) continue;
      const span = (frames[frames.length - 1] - frames[0]) / 1000;
      if (span <= 1e-6) continue;
      const a = vals[0];
      const b = vals[vals.length - 1];
      const u = (b[0] - a[0]) / span;
      const v = (b[1] - a[1]) / span;
      if (Math.abs(u) < 1e-6 && Math.abs(v) < 1e-6) continue;
      if (!uvScroll[tr.name]) uvScroll[tr.name] = {};
      uvScroll[tr.name][matName] = [Math.round(u * 1000) / 1000, Math.round(v * 1000) / 1000];
    }
  });
  return { materials, uvScroll };
}

/**
 * glTF embeds the model's own textures. Multi-material models (Siege Tank,
 * Hellion, Thor …) have no clean base-texture overrides, which left the
 * export's textures/ folder empty — copy the embedded images out as
 * textures/<material>_<slot>.png instead.
 */
function writeEmbeddedTextures(glbPath, outDir, overrides) {
  if (Object.keys(overrides || {}).length > 0) return 0;
  const glb = fs.readFileSync(glbPath);
  if (glb.length < 20 || glb.readUInt32LE(0) !== 0x46546c67) return 0;
  let off = 12;
  let json = null;
  let binOff = -1;
  while (off + 8 <= glb.length) {
    const len = glb.readUInt32LE(off);
    const type = glb.readUInt32LE(off + 4);
    const dataOff = off + 8;
    if (type === 0x4e4f534a) json = JSON.parse(glb.toString('utf8', dataOff, dataOff + len));
    else if (type === 0x004e4942) binOff = dataOff;
    off = dataOff + len;
  }
  if (!json || binOff < 0) return 0;
  let written = 0;
  const seen = new Set();
  (json.materials || []).forEach((mat, mi) => {
    const m = /^material_(\d+)$/.exec(mat.name || '');
    const matTag = m ? 'material_' + m[1] : 'material_' + mi;
    const pbr = mat.pbrMetallicRoughness || {};
    const slots = [
      [pbr.baseColorTexture, 'basecolor'],
      [mat.normalTexture, 'normal'],
      [mat.emissiveTexture, 'emissive'],
      [mat.occlusionTexture, 'ao'],
    ];
    for (const [ref, label] of slots) {
      if (!ref) continue;
      const idx = ref.index !== undefined ? ref.index : ref;
      const tex = (json.textures || [])[idx];
      if (!tex || tex.source === undefined) continue;
      const img = (json.images || [])[tex.source];
      if (!img || img.bufferView === undefined) continue;
      const key = matTag + ':' + label;
      if (seen.has(key)) continue;
      seen.add(key);
      const bv = json.bufferViews[img.bufferView];
      const start = binOff + (bv.byteOffset || 0);
      const ext = img.mimeType === 'image/jpeg' ? '.jpg' : '.png';
      fs.writeFileSync(path.join(outDir, `${matTag}_${label}${ext}`), glb.subarray(start, start + bv.byteLength));
      written++;
    }
  });
  return written;
}

/**
 * Extract everything needed to preview one unit into outDir.
 * job = {
 *   model: { m3, anims: [casc], textures: [casc], baseTextures: {albedo,normal,...} },
 *   sounds: [{event,label,assets:[{casc,name}]}],
 *   icon: {casc} | null
 * }
 */
function extractUnit(storagePath, job, outDir) {
  const storage = Storage.open(storagePath);
  const tmp = path.join(outDir, '_tmp');
  clearDir(tmp);
  fs.mkdirSync(outDir, { recursive: true });

  const m3File = extractOne(storage, job.model.m3, path.join(tmp, 'model'), 'model.m3');
  if (!m3File) {
    storage.close();
    const fail = { ok: false, error: '无法读取模型文件' };
    fs.writeFileSync(path.join(outDir, 'result.json'), JSON.stringify(fail, null, 2), 'utf8');
    return fail;
  }

  const animFiles = [];
  for (const casc of job.model.anims || []) {
    const f = extractOne(storage, casc, path.join(tmp, 'anims'), safeName(normPath(casc).split('/').pop()));
    if (f) animFiles.push(f);
  }

  const cascadeTextures = new Set(job.model.textures || []);
  const base = job.model.baseTextures || {};
  for (const p of Object.values(base)) if (p) cascadeTextures.add(p);

  const ddsFiles = [];
  const usedNames = new Set();
  const texDir = path.join(tmp, 'dds');
  for (const casc of cascadeTextures) {
    let name = safeName(normPath(casc).split('/').pop());
    if (usedNames.has(name)) name = safeName(path.basename(path.dirname(normPath(casc))) + '_' + name);
    usedNames.add(name);
    const f = extractOne(storage, casc, texDir, name);
    if (f) ddsFiles.push(f);
  }
  const pngDir = path.join(tmp, 'png');
  const pngs = convertDdsToPng(ddsFiles, pngDir);

  // Persist the base albedo/normal overrides for Godot. m3-to-glb embeds the
  // model's own (sometimes blood/decal) textures; the viewer swaps in the
  // clean base textures and applies team colour using their alpha masks.
  const texturesOut = path.join(outDir, 'textures');
  fs.mkdirSync(texturesOut, { recursive: true });
  const overrides = {};
  for (const [kind, casc] of Object.entries(base)) {
    if (!casc) continue;
    const srcName = path.basename(normPath(casc)).replace(/\.[^.]+$/, '') + '.png';
    const src = path.join(pngDir, srcName);
    if (fs.existsSync(src)) {
      const dst = path.join(texturesOut, kind + '.png');
      fs.copyFileSync(src, dst);
      overrides[kind] = path.basename(dst);
      if (kind === 'normal') {
        try {
          unpackPackedNormalPng(dst);
        } catch (e) {
          // Leave the converted PNG as-is if it can't be decoded.
        }
      }
    }
  }

  const glb = path.join(outDir, 'model.glb');
  const conv = runConverter(m3File, pngDir, glb, animFiles);
  if (!fs.existsSync(glb)) {
    storage.close();
    fs.rmSync(tmp, { recursive: true, force: true });
    const fail = { ok: false, error: 'm3-to-glb 转换失败: ' + conv.stderr.slice(0, 500) };
    fs.writeFileSync(path.join(outDir, 'result.json'), JSON.stringify(fail, null, 2), 'utf8');
    return fail;
  }
  try {
    patchInverseBindMatrices(glb, m3File);
  } catch (e) {
    // Keep the converter output if the M3 table can't be read for this model.
  }
  let matInfo = { materials: {}, uvScroll: {} };
  try {
    matInfo = m3MaterialInfo(m3File);
  } catch (e) {
    // Fall back to team colour on every material and no UV scroll.
  }
  try {
    writeEmbeddedTextures(glb, texturesOut, overrides);
  } catch (e) {
    // The glb still contains the textures even if the copies can't be written.
  }

  const soundsOut = path.join(outDir, 'sounds');
  fs.mkdirSync(soundsOut, { recursive: true });
  const soundResult = [];
  const usedSound = new Set();
  for (const ev of job.sounds || []) {
    const files = [];
    for (const a of ev.assets || []) {
      let name = safeName(a.name || normPath(a.casc).split('/').pop());
      if (usedSound.has(name)) name = safeName(require('crypto').createHash('sha1').update(a.casc).digest('hex').slice(0, 8) + '_' + name);
      usedSound.add(name);
      const f = extractOne(storage, a.casc, soundsOut, name);
      if (f) {
        if (f.toLowerCase().endsWith('.wav')) {
          try {
            const pcm = decodeImaAdpcmWav(fs.readFileSync(f));
            if (pcm) fs.writeFileSync(f, pcm);
          } catch (e) { /* play what we can */ }
        }
        files.push(name);
      }
    }
    if (files.length) soundResult.push({ event: ev.event, label: ev.label, files });
  }

  if (job.icon && job.icon.casc) {
    const iconDds = extractOne(storage, job.icon.casc, path.join(tmp, 'icon'), 'icon' + path.extname(normPath(job.icon.casc)));
    if (iconDds && /\.(dds|tga)$/i.test(iconDds)) {
      const out = convertDdsToPng([iconDds], path.join(tmp, 'iconpng'));
      if (out.length) fs.copyFileSync(out[0], path.join(outDir, 'icon.png'));
    } else if (iconDds) {
      fs.copyFileSync(iconDds, path.join(outDir, 'icon.png'));
    }
  }

  fs.rmSync(tmp, { recursive: true, force: true });
  storage.close();

  const meta = {
    glb: 'model.glb',
    textures: overrides,
    sounds: soundResult,
  };
  fs.writeFileSync(path.join(outDir, 'meta.json'), JSON.stringify(meta, null, 2), 'utf8');
  const result = {
    ok: true,
    glb,
    textures: overrides,
    sounds: soundResult,
    materials: matInfo.materials,
    uvScroll: matInfo.uvScroll,
  };
  fs.writeFileSync(path.join(outDir, 'result.json'), JSON.stringify(result, null, 2), 'utf8');
  return result;
}

function buildIcons(storagePath, catalogJson, outDir) {
  const catalog = JSON.parse(fs.readFileSync(catalogJson, 'utf8'));
  const storage = Storage.open(storagePath);
  fs.mkdirSync(outDir, { recursive: true });
  const tmp = path.join(outDir, '_tmp');
  clearDir(tmp);
  const items = (catalog.icons || []).filter((i) => i.casc);
  const uniq = new Map();
  for (const it of items) if (!uniq.has(it.casc)) uniq.set(it.casc, it.file);

  const ddsFiles = [];
  const nameToFile = new Map();
  const directPng = [];
  let n = 0;
  for (const [casc, file] of uniq) {
    const ext = path.extname(normPath(casc)).toLowerCase();
    const name = 'i' + (n++) + ext;
    const f = extractOne(storage, casc, path.join(tmp, 'dds'), name);
    if (!f) continue;
    if (ext === '.png') {
      directPng.push([f, file]);
    } else {
      ddsFiles.push(f);
      nameToFile.set(name.replace(/\.[^.]+$/, ''), file);
    }
  }
  const pngDir = path.join(tmp, 'png');
  const pngs = convertDdsToPng(ddsFiles, pngDir);
  let ok = 0;
  for (const [src, file] of directPng) {
    const dst = path.join(outDir, file);
    fs.mkdirSync(path.dirname(dst), { recursive: true });
    fs.copyFileSync(src, dst);
    ok++;
  }
  for (const png of pngs) {
    const key = path.basename(png).replace(/\.png$/, '');
    const file = nameToFile.get(key);
    if (!file) continue;
    // Some icons are PNGs already (rare).
    const dst = path.join(outDir, file);
    fs.mkdirSync(path.dirname(dst), { recursive: true });
    fs.copyFileSync(png, dst);
    ok++;
  }
  storage.close();
  fs.rmSync(tmp, { recursive: true, force: true });
  return { ok: true, extracted: ok, total: uniq.size };
}

module.exports = { extractUnit, buildIcons, decodeImaAdpcmWav };