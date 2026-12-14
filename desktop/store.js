// Trusted devices + machine id, saved as JSON. Tokens are stored only as SHA-256 hashes.
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const sha = (s) => crypto.createHash('sha256').update(s).digest('hex');

class Store {
  constructor(file) {
    this.file = file;
    this.data = { machineId: crypto.randomUUID(), devices: {} };
    try {
      const loaded = JSON.parse(fs.readFileSync(file, 'utf8'));
      this.data = { ...this.data, ...loaded, devices: loaded.devices || {} };
    } catch (_) { /* first run */ }
    this.save();
  }

  save() {
    fs.mkdirSync(path.dirname(this.file), { recursive: true });
    fs.writeFileSync(this.file, JSON.stringify(this.data, null, 2));
  }

  get machineId() { return this.data.machineId; }

  addDevice(deviceId, name, token) {
    this.data.devices[deviceId] = { name, tokenHash: sha(token), added: new Date().toISOString() };
    this.save();
  }

  removeDevice(deviceId) {
    delete this.data.devices[deviceId];
    this.save();
  }

  checkToken(deviceId, token) {
    const d = this.data.devices[deviceId];
    if (!d || typeof token !== 'string') return false;
    const a = Buffer.from(d.tokenHash, 'hex');
    const b = Buffer.from(sha(token), 'hex');
    return a.length === b.length && crypto.timingSafeEqual(a, b);
  }

  list() {
    return Object.entries(this.data.devices).map(([id, d]) => ({ id, name: d.name, added: d.added }));
  }
}

module.exports = { Store };
