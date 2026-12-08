import fs from 'fs';
import path from 'path';

/**
 * Small persistent key/value store for WhatsApp LID and customer mappings.
 * The file is created with owner-only permissions; the systemd worker also
 * runs with UMask=0077 and a dedicated unprivileged account.
 */
export class WaLidStore {
  constructor(filePath, maxEntries = 10000) {
    this.filePath = path.resolve(filePath);
    this.maxEntries = maxEntries;
    this.store = new Map();
    this.load();
  }

  load() {
    try {
      if (!fs.existsSync(this.filePath)) return;
      const raw = fs.readFileSync(this.filePath, 'utf8');
      const parsed = JSON.parse(raw);
      if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
        throw new Error('Format penyimpanan LID tidak valid');
      }
      for (const [key, value] of Object.entries(parsed).slice(-this.maxEntries)) {
        if (typeof key === 'string' && key && typeof value === 'string') {
          this.store.set(key, value);
        }
      }
    } catch (err) {
      console.warn('[WA LID Store] Tidak dapat membaca file mapping:', err.message);
      this.store.clear();
    }
  }

  get(key) {
    if (key === undefined || key === null) return undefined;
    return this.store.get(String(key));
  }

  set(key, value) {
    if (key === undefined || key === null || value === undefined || value === null) return;
    const normalizedKey = String(key).trim();
    const normalizedValue = String(value).trim();
    if (!normalizedKey || !normalizedValue) return;

    this.store.delete(normalizedKey);
    this.store.set(normalizedKey, normalizedValue);
    while (this.store.size > this.maxEntries) {
      const oldestKey = this.store.keys().next().value;
      this.store.delete(oldestKey);
    }
    this.save();
  }

  getAll() {
    return Object.fromEntries(this.store);
  }

  save() {
    const dir = path.dirname(this.filePath);
    fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
    const tempPath = this.filePath + '.tmp';
    fs.writeFileSync(tempPath, JSON.stringify(this.getAll()), { encoding: 'utf8', mode: 0o600 });
    fs.chmodSync(tempPath, 0o600);
    fs.renameSync(tempPath, this.filePath);
    fs.chmodSync(this.filePath, 0o600);
  }
}
