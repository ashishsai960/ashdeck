// WebSocket server + pairing/permission protocol. No Electron imports here so it can be tested with plain Node.
//
// Phone -> agent messages (all JSON, each with a numeric "id"; the reply echoes it):
//   {type:"hello", deviceId, deviceName, token?, code?}
//   {type:"list_apps"}            -> {type:"apps", apps:[{name,path}]}
//   {type:"get_icon", path}       -> {type:"icon", icon:"<base64 png>"|null}
//   {type:"run", action:{kind:"app"|"url"|"folder", target}} -> {type:"result", ok:true}
//   {type:"ping"}                 -> {type:"pong"}
// Hello replies: {type:"welcome", machine, token?} | {type:"denied", reason}
const { WebSocketServer } = require('ws');
const crypto = require('crypto');

const MAX_BAD_CODES = 5;

class DeckServer {
  /**
   * @param {object} o
   * @param {number} o.port
   * @param {import('./store').Store} o.store
   * @param {(deviceName:string)=>Promise<'allow'|'once'|'deny'>} o.prompt
   * @param {{listApps:()=>Promise<any[]>, getIcon:(p:string)=>Promise<string|null>, run:(a:any)=>Promise<void>}} o.actions
   * @param {{id:string,name:string,os:string}} o.machine
   * @param {()=>void} [o.onChange] called when pairing code or connections change
   */
  constructor(o) {
    Object.assign(this, o);
    this.clients = new Set(); // {ws, device}
    this.badCodes = 0;
    this.newCode();
  }

  newCode() {
    this.pairCode = String(crypto.randomInt(0, 1000000)).padStart(6, '0');
    this.badCodes = 0;
    this.onChange && this.onChange();
  }

  start() {
    return new Promise((resolve, reject) => {
      this.wss = new WebSocketServer({ port: this.port, host: '0.0.0.0', maxPayload: 64 * 1024 });
      this.wss.on('listening', resolve);
      this.wss.on('error', reject);
      this.wss.on('connection', (ws) => this._handle(ws));
    });
  }

  stop() {
    for (const c of this.clients) c.ws.terminate();
    return new Promise((r) => (this.wss ? this.wss.close(() => r()) : r()));
  }

  connectedDevices() {
    return [...this.clients].filter((c) => c.device).map((c) => c.device);
  }

  /** Kick a device off (used when you remove it from trusted devices). */
  disconnect(deviceId) {
    for (const c of this.clients) if (c.device && c.device.deviceId === deviceId) c.ws.close();
  }

  _handle(ws) {
    const client = { ws, device: null, pending: false };
    this.clients.add(client);
    ws.on('close', () => { this.clients.delete(client); this.onChange && this.onChange(); });

    const send = (o) => { if (ws.readyState === 1) ws.send(JSON.stringify(o)); };

    ws.on('message', async (raw) => {
      let msg;
      try { msg = JSON.parse(raw.toString()); } catch (_) { return; }
      if (!msg || typeof msg !== 'object') return;
      const reply = (o) => send({ id: msg.id, ...o });

      // ---- not yet allowed: only "hello" is accepted ----
      if (!client.device) {
        if (msg.type !== 'hello') return reply({ type: 'error', error: 'not_connected' });
        if (client.pending) return;
        const deviceId = String(msg.deviceId || '').slice(0, 64);
        const deviceName = String(msg.deviceName || 'Unknown phone').slice(0, 64);
        if (!deviceId) return reply({ type: 'denied', reason: 'bad_request' });

        // Already trusted ("Allow")? Connect silently.
        if (msg.token && this.store.checkToken(deviceId, msg.token)) {
          client.device = { deviceId, deviceName };
          this.onChange && this.onChange();
          return reply({ type: 'welcome', machine: this.machine });
        }

        // New pairing needs the 6-digit code shown on the computer.
        if (String(msg.code || '') !== this.pairCode) {
          if (++this.badCodes >= MAX_BAD_CODES) this.newCode();
          reply({ type: 'denied', reason: msg.token && !msg.code ? 'token_invalid' : 'bad_code' });
          return ws.close();
        }

        client.pending = true;
        let choice = 'deny';
        try { choice = await this.prompt(deviceName); } catch (_) { /* treat as deny */ }
        client.pending = false;
        if (ws.readyState !== 1) return;

        if (choice !== 'allow' && choice !== 'once') {
          reply({ type: 'denied', reason: 'user_denied' });
          return ws.close();
        }
        client.device = { deviceId, deviceName };
        let token;
        if (choice === 'allow') {
          token = crypto.randomBytes(32).toString('hex');
          this.store.addDevice(deviceId, deviceName, token);
        }
        this.newCode(); // a code works for one pairing only
        return reply({ type: 'welcome', machine: this.machine, token: token || null });
      }

      // ---- connected ----
      try {
        switch (msg.type) {
          case 'ping': return reply({ type: 'pong' });
          case 'list_apps': return reply({ type: 'apps', apps: await this.actions.listApps() });
          case 'get_icon': return reply({ type: 'icon', icon: await this.actions.getIcon(String(msg.path || '')) });
          case 'run': await this.actions.run(msg.action); return reply({ type: 'result', ok: true });
          default: return reply({ type: 'error', error: 'unknown_type' });
        }
      } catch (e) {
        return reply({ type: 'error', error: e.message || String(e) });
      }
    });
  }
}

module.exports = { DeckServer };
