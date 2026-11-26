'use strict';

const fs = require('fs');
const path = require('path');

const LOC_MARKER = '// Antigravity 2.0 Chinese Localization Engine';
const HOOK_MARKER = '/* @antigravity-cn-updater-hook */';

const asarPath = process.argv[2] || path.join(
  process.env.LOCALAPPDATA || path.join(require('os').homedir(), 'AppData', 'Local'),
  'Programs',
  'antigravity',
  'resources',
  'app.asar'
);

try {
  if (!fs.existsSync(asarPath)) process.exit(3);
  const buf = fs.readFileSync(asarPath);
  const hasLoc = buf.includes(LOC_MARKER);
  const hasHook = buf.includes(HOOK_MARKER);
  process.exit(hasLoc && hasHook ? 0 : 2);
} catch {
  process.exit(3);
}
