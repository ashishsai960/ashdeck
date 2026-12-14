// Protocol test with fake actions and a scripted Allow/Allow once/Deny prompt. Run: node test.js
const assert = require('assert');
const os = require('os');
const path = require('path');
const fs = require('fs');
const WebSocket = require('ws');
const { DeckServer } = require('./server');
const { Store } = require('./store');

const PORT = 18765;
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'ashdeck-'));
const store = new Store(path.join(tmp, 'trusted.json'));
const answers = [];
const ran = [];
const server = new DeckServer({
  port: PORT, store,
  prompt: async () => answers.shift(),
  actions: {
    listApps: async () => [{ name: 'Code', path: '/Applications/Code.app' }],
    getIcon: async () => null,
    run: async (a) => { if (a.kind === 'bad') throw new Error('nope'); ran.push(a); },
  },
  machine: { id: 'm1', name: 'test', os: 'test' },
});

function client() {
  return new Promise((res) => {
    const ws = new WebSocket(`ws://127.0.0.1:${PORT}`);
    let seq = 0; const waiting = new Map();
    ws.on('message', (m) => { const d = JSON.parse(m); waiting.get(d.id)?.(d); });
    ws.req = (o) => new Promise((r) => { const id = ++seq; waiting.set(id, r); ws.send(JSON.stringify({ id, ...o })); });
    ws.on('open', () => res(ws));
  });
}

(async () => {
  await server.start();

  // wrong code
  let c = await client();
  let r = await c.req({ type: 'hello', deviceId: 'p1', deviceName: 'Pixel', code: '000000x' });
  assert.equal(r.type, 'denied'); assert.equal(r.reason, 'bad_code');

  // commands before pairing are refused
  c = await client();
  r = await c.req({ type: 'run', action: { kind: 'url', target: 'https://x.com' } });
  assert.equal(r.error, 'not_connected');

  // Deny
  answers.push('deny');
  r = await c.req({ type: 'hello', deviceId: 'p1', deviceName: 'Pixel', code: server.pairCode });
  assert.equal(r.reason, 'user_denied');

  // Allow once -> no token, code rotates
  c = await client();
  answers.push('once');
  const code1 = server.pairCode;
  r = await c.req({ type: 'hello', deviceId: 'p1', deviceName: 'Pixel', code: code1 });
  assert.equal(r.type, 'welcome'); assert.equal(r.token, null);
  assert.notEqual(server.pairCode, code1);
  r = await c.req({ type: 'run', action: { kind: 'url', target: 'https://github.com' } });
  assert.equal(r.ok, true);
  r = await c.req({ type: 'run', action: { kind: 'bad', target: 'x' } });
  assert.equal(r.error, 'nope');
  c.close();

  // reusing old code fails
  c = await client();
  r = await c.req({ type: 'hello', deviceId: 'p1', deviceName: 'Pixel', code: code1 });
  assert.equal(r.reason, 'bad_code');

  // Allow -> token, then reconnect with token without prompt
  c = await client();
  answers.push('allow');
  r = await c.req({ type: 'hello', deviceId: 'p1', deviceName: 'Pixel', code: server.pairCode });
  assert.ok(r.token && r.token.length === 64);
  const token = r.token;
  c.close();
  c = await client();
  r = await c.req({ type: 'hello', deviceId: 'p1', deviceName: 'Pixel', token });
  assert.equal(r.type, 'welcome');
  r = await c.req({ type: 'list_apps' });
  assert.equal(r.apps[0].name, 'Code');

  // revoke -> token no longer works
  store.removeDevice('p1');
  const c2 = await client();
  r = await c2.req({ type: 'hello', deviceId: 'p1', deviceName: 'Pixel', token });
  assert.equal(r.reason, 'token_invalid');

  // 5 bad codes rotate the code
  const before = server.pairCode;
  for (let i = 0; i < 5; i++) { const x = await client(); await x.req({ type: 'hello', deviceId: 'z', code: 'bad' }); }
  assert.notEqual(server.pairCode, before);

  console.log('All protocol tests passed. Actions run:', ran.length);
  await server.stop();
  process.exit(0);
})().catch((e) => { console.error(e); process.exit(1); });
