'use strict';

const fs = require('fs');
const os = require('os');
const crypto = require('crypto');
const path = require('path');
const { Storage } = require('@jamiephan/casclib');
const { buildCatalog } = require('./lib/catalog');
const { extractUnit, buildIcons } = require('./lib/assets');

// CascLib's native bindings can't open install paths containing non-ANSI
// characters (the Chinese client lives under D:\星际争霸2\...). A directory
// junction in the temp folder gives it an ASCII path to the same storage.
function resolveStorage(storagePath) {
  const abs = path.resolve(storagePath);
  if (/^[\x00-\x7f]*$/.test(abs)) return abs;
  const link = path.join(os.tmpdir(), 'sc2viewer_storage_' +
    crypto.createHash('sha1').update(abs).digest('hex').slice(0, 10));
  // 单位模型和动态头像是两个并行运行的 helper 进程：如果每次都先删除再重建
  // 同一个 junction，先启动的进程会打不开存储。已有且指向同一目录时直接复用。
  try {
    const a = fs.realpathSync.native(link).toLowerCase();
    const b = fs.realpathSync.native(abs).toLowerCase();
    if (a === b) return link;
  } catch (e) { /* junction 不存在或失效，下面重建 */ }
  try { fs.rmdirSync(link); } catch (e) { /* not a junction / absent */ }
  try { fs.symlinkSync(abs, link, 'junction'); } catch (e) { /* 另一进程刚好建好，直接复用 */ }
  return link;
}

function usage() {
  console.log(`星际2素材查看器 helper
用法:
  helper.js info <storage>                         打印 build/product JSON
  helper.js build-catalog <storage> <outJson>      扫描 GameData，写 catalog.json
  helper.js build-icons <storage> <catalogJson> <outDir>
  helper.js extract-unit <storage> <jobJson> <outDir>
`);
}

function info(storagePath) {
  const s = Storage.open(storagePath);
  const p = s.getProductInfo();
  console.log(JSON.stringify({ ok: true, build: p.buildNumber, product: p.codeName }));
  s.close();
}

async function main() {
  const [cmd, ...args] = process.argv.slice(2);
  if (!cmd || cmd === '-h' || cmd === '--help') { usage(); return; }
  try {
    if (cmd === 'info') {
      info(resolveStorage(args[0]));
      return;
    }
    if (cmd === 'build-catalog') {
      const [storagePath, outJson, progressFile] = args;
      if (progressFile) {
        fs.mkdirSync(path.dirname(progressFile), { recursive: true });
        fs.writeFileSync(progressFile, '', 'utf8');
      }
      const result = await buildCatalog(resolveStorage(storagePath), {
        progress: (msg) => {
          console.log('PROGRESS ' + msg);
          if (progressFile) fs.appendFileSync(progressFile, msg + '\n', 'utf8');
        },
      });
      fs.mkdirSync(path.dirname(outJson), { recursive: true });
      fs.writeFileSync(outJson, JSON.stringify(result), 'utf8');
      console.log(JSON.stringify({
        ok: true,
        build: result.build,
        profiles: Object.fromEntries(Object.entries(result.profiles).map(([k, v]) => [k, v.units.length])),
        icons: result.icons.length,
      }));
      return;
    }
    if (cmd === 'build-icons') {
      const [storagePath, catalogJson, outDir] = args;
      const result = buildIcons(resolveStorage(storagePath), catalogJson, outDir);
      console.log(JSON.stringify(result));
      return;
    }
    if (cmd === 'extract-unit') {
      const [storagePath, jobJson, outDir] = args;
      const job = JSON.parse(fs.readFileSync(jobJson, 'utf8'));
      const result = extractUnit(resolveStorage(storagePath), job, outDir);
      console.log(JSON.stringify(result));
      return;
    }
    usage();
  } catch (err) {
    console.error(JSON.stringify({ ok: false, error: String(err && err.stack || err) }));
    process.exitCode = 1;
  }
}

main();