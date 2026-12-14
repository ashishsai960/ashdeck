// Finds installed apps: /Applications on Mac, Start Menu shortcuts on Windows.
const fs = require('fs');
const path = require('path');
const os = require('os');

function safeReaddir(dir) {
  try { return fs.readdirSync(dir, { withFileTypes: true }); } catch (_) { return []; }
}

function scanMac() {
  const dirs = [
    '/Applications',
    '/Applications/Utilities',
    '/System/Applications',
    '/System/Applications/Utilities',
    path.join(os.homedir(), 'Applications'),
  ];
  const out = [];
  for (const dir of dirs) {
    for (const e of safeReaddir(dir)) {
      if (e.name.endsWith('.app')) {
        out.push({ name: e.name.replace(/\.app$/, ''), path: path.join(dir, e.name) });
      } else if (e.isDirectory() && dir === '/Applications') {
        // apps inside a vendor folder, e.g. /Applications/Microsoft Office/...
        for (const sub of safeReaddir(path.join(dir, e.name))) {
          if (sub.name.endsWith('.app')) {
            out.push({ name: sub.name.replace(/\.app$/, ''), path: path.join(dir, e.name, sub.name) });
          }
        }
      }
    }
  }
  return out;
}

const SKIP_WIN = /uninstall|readme|help|website|documentation|release notes|license/i;

function walkLnk(dir, depth, out) {
  if (depth > 3) return;
  for (const e of safeReaddir(dir)) {
    const full = path.join(dir, e.name);
    if (e.isDirectory()) walkLnk(full, depth + 1, out);
    else if (e.name.toLowerCase().endsWith('.lnk') && !SKIP_WIN.test(e.name)) {
      out.push({ name: e.name.replace(/\.lnk$/i, ''), path: full });
    }
  }
}

function scanWindows() {
  const out = [];
  const roots = [
    path.join(process.env.ProgramData || 'C:\\ProgramData', 'Microsoft', 'Windows', 'Start Menu', 'Programs'),
    process.env.APPDATA && path.join(process.env.APPDATA, 'Microsoft', 'Windows', 'Start Menu', 'Programs'),
  ].filter(Boolean);
  for (const r of roots) walkLnk(r, 0, out);
  return out;
}

function scanApps(platform = process.platform) {
  const list = platform === 'darwin' ? scanMac() : platform === 'win32' ? scanWindows() : [];
  const seen = new Map();
  for (const a of list) if (!seen.has(a.name.toLowerCase())) seen.set(a.name.toLowerCase(), a);
  return [...seen.values()].sort((a, b) => a.name.localeCompare(b.name));
}

module.exports = { scanApps };
