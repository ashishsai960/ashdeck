// AshDeck desktop agent (Electron): tray icon, pairing window, Allow / Allow once / Deny prompt.
const { app, Tray, Menu, BrowserWindow, dialog, shell, nativeImage } = require('electron');
const fs = require('fs');
const os = require('os');
const path = require('path');
const QRCode = require('qrcode');
const { Store } = require('./store');
const { DeckServer } = require('./server');
const { scanApps } = require('./apps');

const PORT = 8765;
let tray, pairWin, store, server, apps = [];

if (!app.requestSingleInstanceLock()) app.quit();
app.on('second-instance', () => showPairWindow());
app.on('window-all-closed', (e) => e.preventDefault()); // keep running in the tray

function lanAddresses() {
  const out = [];
  for (const list of Object.values(os.networkInterfaces())) {
    for (const a of list || []) if (a.family === 'IPv4' && !a.internal) out.push(a.address);
  }
  // put the usual home/office Wi-Fi ranges first
  return out.sort((a, b) => (/^192\.168\./.test(b) ? 1 : 0) - (/^192\.168\./.test(a) ? 1 : 0));
}

function refreshApps() {
  apps = scanApps();
  return apps;
}

const actions = {
  async listApps() { return refreshApps(); },

  async getIcon(p) {
    if (!apps.some((a) => a.path === p)) return null;
    try {
      const img = await app.getFileIcon(p, { size: 'large' });
      return img.resize({ width: 96, height: 96 }).toPNG().toString('base64');
    } catch (_) { return null; }
  },

  async run(a) {
    if (!a || typeof a.target !== 'string') throw new Error('Bad action');
    switch (a.kind) {
      case 'url': {
        const u = new URL(a.target);
        if (!['http:', 'https:'].includes(u.protocol)) throw new Error('Only http/https links are allowed');
        await shell.openExternal(u.href);
        return;
      }
      case 'app': {
        // Only apps found by the scanner can be launched, so a phone can't run any random file.
        if (!apps.some((x) => x.path === a.target)) refreshApps();
        if (!apps.some((x) => x.path === a.target)) throw new Error('App not found on this computer');
        const err = await shell.openPath(a.target);
        if (err) throw new Error(err);
        return;
      }
      case 'folder': {
        let st;
        try { st = fs.statSync(a.target); } catch (_) { throw new Error('Folder not found'); }
        if (!st.isDirectory()) throw new Error('That path is not a folder');
        const err = await shell.openPath(a.target);
        if (err) throw new Error(err);
        return;
      }
      default:
        throw new Error('Unknown action type');
    }
  },
};

async function askPermission(deviceName) {
  app.focus({ steal: true });
  const { response } = await dialog.showMessageBox({
    type: 'question',
    title: 'AshDeck',
    message: `"${deviceName}" wants to connect to this computer`,
    detail: 'Allow: remember this phone\nAllow once: only until it disconnects\nDeny: block this request',
    buttons: ['Allow', 'Allow once', 'Deny'],
    defaultId: 2,
    cancelId: 2,
    noLink: true,
  });
  return ['allow', 'once', 'deny'][response];
}

async function pairHtml() {
  const hosts = lanAddresses();
  const payload = JSON.stringify({ v: 1, app: 'ashdeck', hosts, port: PORT, code: server.pairCode, name: os.hostname() });
  const qr = await QRCode.toDataURL(payload, { width: 260, margin: 1 });
  const ipText = hosts.length ? hosts.join('<br>') : 'No Wi-Fi/LAN connection found';
  return `<!doctype html><html><head><meta charset="utf-8"><title>AshDeck - Pair phone</title>
  <style>body{font-family:-apple-system,Segoe UI,sans-serif;margin:0;padding:24px;text-align:center;background:#111827;color:#f9fafb}
  h2{margin:0 0 4px}p{color:#9ca3af;margin:4px 0 16px}img{background:#fff;border-radius:12px;padding:8px}
  .code{font-size:34px;letter-spacing:8px;font-weight:700;margin:16px 0 4px}.box{display:inline-block;text-align:left;background:#1f2937;border-radius:10px;padding:10px 16px;margin-top:8px;font-size:14px}</style></head>
  <body><h2>Pair your phone</h2><p>Open AshDeck on your phone and scan this code</p>
  <img src="${qr}" width="260" height="260"><div class="code">${server.pairCode}</div><p>Pairing code (single use)</p>
  <div class="box"><b>Manual entry</b><br>IP: ${ipText}<br>Port: ${PORT}</div></body></html>`;
}

async function showPairWindow() {
  if (!pairWin || pairWin.isDestroyed()) {
    pairWin = new BrowserWindow({
      width: 380, height: 560, resizable: false, title: 'AshDeck',
      backgroundColor: '#111827', autoHideMenuBar: true,
      webPreferences: { javascript: false },
    });
  }
  await pairWin.loadURL('data:text/html;charset=utf-8,' + encodeURIComponent(await pairHtml()));
  pairWin.show();
  pairWin.focus();
}

function rebuildMenu() {
  if (!tray) return;
  const connected = server ? server.connectedDevices() : [];
  const trusted = store.list();
  const login = app.getLoginItemSettings().openAtLogin;
  tray.setToolTip(`AshDeck - ${connected.length} phone(s) connected`);
  tray.setContextMenu(Menu.buildFromTemplate([
    { label: `AshDeck (port ${PORT})`, enabled: false },
    { label: connected.length ? `Connected: ${connected.map((d) => d.deviceName).join(', ')}` : 'No phone connected', enabled: false },
    { type: 'separator' },
    { label: 'Pair a phone…', click: () => showPairWindow() },
    {
      label: 'Trusted phones',
      submenu: trusted.length
        ? trusted.map((d) => ({
            label: d.name,
            submenu: [{
              label: 'Remove (revoke access)',
              click: () => { store.removeDevice(d.id); server.disconnect(d.id); rebuildMenu(); },
            }],
          }))
        : [{ label: 'None yet', enabled: false }],
    },
    { type: 'separator' },
    { label: 'Start at login', type: 'checkbox', checked: login, click: (i) => { app.setLoginItemSettings({ openAtLogin: i.checked }); } },
    { label: 'Quit AshDeck', click: () => app.exit(0) },
  ]));
}

app.whenReady().then(async () => {
  if (process.platform === 'darwin' && app.dock) app.dock.hide();

  store = new Store(path.join(app.getPath('userData'), 'trusted.json'));
  refreshApps();

  const iconFile = process.platform === 'darwin' ? 'trayTemplate.png' : 'tray.png';
  const img = nativeImage.createFromPath(path.join(__dirname, 'assets', iconFile));
  if (process.platform === 'darwin') img.setTemplateImage(true);
  tray = new Tray(img);
  tray.on('click', () => { if (process.platform === 'win32') showPairWindow(); });

  server = new DeckServer({
    port: PORT,
    store,
    prompt: askPermission,
    actions,
    machine: { id: store.machineId, name: os.hostname(), os: process.platform },
    onChange: () => {
      rebuildMenu();
      if (pairWin && !pairWin.isDestroyed() && pairWin.isVisible()) showPairWindow(); // new code -> refresh QR
    },
  });

  try {
    await server.start();
  } catch (e) {
    dialog.showErrorBox('AshDeck', `Could not start on port ${PORT}: ${e.message}\nIs AshDeck already running?`);
    app.exit(1);
    return;
  }

  rebuildMenu();
  if (store.list().length === 0) showPairWindow(); // first run
});
