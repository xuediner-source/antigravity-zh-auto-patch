'use strict';

const fs = require('fs');
const path = require('path');
const vm = require('vm');

const HOOK_START = '/* @antigravity-cn-updater-hook */';
const HOOK_END = '/* @antigravity-cn-updater-hook:end */';

const BOOTSTRAP_CODE = `${HOOK_START}
try {
  const _p = require('path');
  const _o = require('os');
  let _f;
  try { _f = require('original-fs'); } catch { _f = require('fs'); }
  const _local = process.env.LOCALAPPDATA || _p.join(_o.homedir(), 'AppData', 'Local');
  const _hookPath = _p.join(_local, 'AntigravityChineseLocalization', 'runtime', 'updaterHook.js');
  if (_f.existsSync(_hookPath)) {
    const _init = require(_hookPath);
    if (typeof _init === 'function') {
      _init({
        baseDir: _p.join(_local, 'AntigravityChineseLocalization'),
        asarPath: _p.join(_p.dirname(process.execPath), 'resources', 'app.asar'),
        exePath: process.execPath,
      });
    }
  }
} catch (_err) {
  console.error('[antigravity-cn-updater-hook]', _err);
}
${HOOK_END}`;

function stripExistingHook(code) {
  const sIdx = code.indexOf(HOOK_START);
  if (sIdx === -1) return code;
  const eIdx = code.indexOf(HOOK_END, sIdx);
  if (eIdx === -1) return code;
  const before = code.slice(0, sIdx).replace(/\s+$/, '');
  const after = code.slice(eIdx + HOOK_END.length).replace(/^\s+/, '');
  return before ? `${before}\n${after}` : after;
}

function injectUpdaterBootstrap(mainJsPath) {
  if (!fs.existsSync(mainJsPath)) {
    throw new Error(`Missing main entry: ${mainJsPath}`);
  }
  let code = stripExistingHook(fs.readFileSync(mainJsPath, 'utf8'));
  const strictMatch = code.match(/^(['"]use strict['"];?\r?\n)/);
  if (strictMatch) {
    code = `${strictMatch[1]}${BOOTSTRAP_CODE}\n${code.slice(strictMatch[1].length)}`;
  } else {
    code = `${BOOTSTRAP_CODE}\n${code}`;
  }
  fs.writeFileSync(mainJsPath, code, 'utf8');
}

function collectJsFiles(dir, relBase = '', out = []) {
  if (!fs.existsSync(dir)) return out;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const rel = relBase ? `${relBase}/${entry.name}` : entry.name;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      collectJsFiles(full, rel, out);
    } else if (entry.isFile() && entry.name.endsWith('.js')) {
      out.push(rel);
    }
  }
  return out;
}

function validateJsSyntax(extractDir) {
  const distDir = path.join(extractDir, 'dist');
  const targets = collectJsFiles(distDir, 'dist');
  let checked = 0;
  for (const rel of targets) {
    const full = path.join(extractDir, rel);
    const src = fs.readFileSync(full, 'utf8');
    new vm.Script(src, { filename: rel });
    checked++;
  }
  return checked;
}

const extractDir = process.argv[2];
if (!extractDir) {
  console.error('Usage: node inject-hook.js <extractDir>');
  process.exit(1);
}

injectUpdaterBootstrap(path.join(extractDir, 'dist', 'main.js'));
const count = validateJsSyntax(extractDir);
console.log(`[OK] Injected updater hook and syntax-checked ${count} JS files.`);
