const fs = require('fs');
const path = require('path');

async function seedMongo(mongoUrl, gDir) {
  let MongoClient;
  const tryPaths = [
    'mongodb',
    gDir ? path.join(gDir, 'node_modules', 'mongodb') : null,
    '/usr/lib/node_modules/genieacs/node_modules/mongodb',
    '/usr/local/lib/node_modules/genieacs/node_modules/mongodb',
    '/opt/genieacs/node_modules/mongodb'
  ].filter(Boolean);

  for (const p of tryPaths) {
    try {
      MongoClient = require(p).MongoClient;
      if (MongoClient) {
        console.log(`[Seed] Menggunakan driver MongoDB dari: ${p}`);
        break;
      }
    } catch (e) {}
  }

  if (!MongoClient) {
    console.error('[Error] Driver MongoDB tidak ditemukan di node_modules.');
    process.exit(1);
  }

  const seedPath = path.join(__dirname, 'templates', 'genieacs-seed-data.json');
  if (!fs.existsSync(seedPath)) {
    console.error('[Error] File seed data tidak ditemukan di:', seedPath);
    process.exit(1);
  }

  const seed = JSON.parse(fs.readFileSync(seedPath, 'utf8'));

  const candidateUris = [
    mongoUrl,
    process.env.GENIEACS_MONGODB_CONNECTION_URL,
  ].filter(Boolean);

  let client = null;
  let db = null;

  for (const uri of candidateUris) {
    try {
      console.log('[Seed] Mencoba koneksi menggunakan URI dari environment (nilai disembunyikan).');
      client = new MongoClient(uri, { serverSelectionTimeoutMS: 4000 });
      await client.connect();
      db = client.db();
      console.log('[Seed] Koneksi MongoDB berhasil.');
      break;
    } catch (err) {
      console.log(`[Seed] Koneksi gagal (${err.name || 'MongoError'}); detail koneksi disembunyikan.`);
      client = null;
    }
  }

  if (!db) {
    console.error('[Error] Gagal terhubung ke MongoDB dengan semua URI.');
    process.exit(1);
  }

  // 1. Virtual Parameters
  if (Array.isArray(seed.virtualParameters)) {
    let vpCount = 0;
    let vpUpdated = 0;
    let vpUnchanged = 0;
    const managedScriptParameters = new Set(['RXPower', 'gettemp']);

    for (const vp of seed.virtualParameters) {
      let result;
      if (managedScriptParameters.has(vp._id) && typeof vp.script === 'string') {
        // Sinkronkan hanya script VP optik yang dikelola project; field lain tetap dipertahankan.
        result = await db.collection('virtualParameters').updateOne(
          { _id: vp._id },
          { $set: { script: vp.script } },
          { upsert: true }
        );
        if (result.upsertedCount) vpCount++;
        else if (result.modifiedCount) vpUpdated++;
        else vpUnchanged++;
      } else {
        result = await db.collection('virtualParameters').updateOne(
          { _id: vp._id },
          { $setOnInsert: vp },
          { upsert: true }
        );
        if (result.upsertedCount) vpCount++;
        else vpUnchanged++;
      }
    }
    console.log(`[Seed] VirtualParameters baru: ${vpCount}; script optik diperbarui: ${vpUpdated}; sudah sesuai/tidak dikelola: ${vpUnchanged}.`);
  }

  // 2. Presets
  if (Array.isArray(seed.presets)) {
    let pCount = 0;
    let pSkipped = 0;
    for (const p of seed.presets) {
      const result = await db.collection('presets').updateOne(
        { _id: p._id },
        { $setOnInsert: p },
        { upsert: true }
      );
      if (result.upsertedCount) pCount++;
      else pSkipped++;
    }
    console.log(`[Seed] Presets baru: ${pCount}; sudah ada dan tidak diubah: ${pSkipped}.`);
  }

  // 3. Provisions
  if (Array.isArray(seed.provisions)) {
    let prCount = 0;
    let prUpdated = 0;
    let prUnchanged = 0;

    for (const pr of seed.provisions) {
      let result;
      if (pr._id === 'default' && typeof pr.script === 'string') {
        // Provision default adalah provision bawaan project dan perlu ikut diperbarui saat upgrade.
        result = await db.collection('provisions').updateOne(
          { _id: pr._id },
          { $set: { script: pr.script } },
          { upsert: true }
        );
        if (result.upsertedCount) prCount++;
        else if (result.modifiedCount) prUpdated++;
        else prUnchanged++;
      } else {
        result = await db.collection('provisions').updateOne(
          { _id: pr._id },
          { $setOnInsert: pr },
          { upsert: true }
        );
        if (result.upsertedCount) prCount++;
        else prUnchanged++;
      }
    }
    console.log(`[Seed] Provisions baru: ${prCount}; provision default diperbarui: ${prUpdated}; lainnya dipertahankan: ${prUnchanged}.`);
  }

  // 4. UI Configs (Filters, MultiTabs, Charts, etc.)
  if (Array.isArray(seed.configs)) {
    let cCount = 0;
    let cSkipped = 0;
    for (const c of seed.configs) {
      const result = await db.collection('config').updateOne(
        { _id: c._id },
        { $setOnInsert: c },
        { upsert: true }
      );
      if (result.upsertedCount) cCount++;
      else cSkipped++;
    }
    console.log(`[Seed] Config baru: ${cCount}; sudah ada dan tidak diubah: ${cSkipped}.`);
  }

  // 5. Create default ODP & Device location indexes
  await db.collection('odps').createIndex({ _id: 1 });
  await db.collection('device_locations').createIndex({ _id: 1 });
  await db.collection('customer_sessions').createIndex({ _id: 1 });
  await db.collection('customer_sessions').createIndex({ expires: 1 }, { expireAfterSeconds: 0 });
  await db.collection('customer_otps').createIndex({ expires: 1 }, { expireAfterSeconds: 0 });
  console.log('[Seed] Index database ODP, Pelanggan, dan Sesi berhasil disiapkan.');

  await client.close();
  console.log('[Sukses] Database seeding selesai 100%!');
}

const mongoUrl = process.argv[2] || process.env.GENIEACS_MONGODB_CONNECTION_URL || '';
const gDir = process.argv[3] || '';
seedMongo(mongoUrl, gDir).catch(err => {
  console.error('[Error seedMongo]:', err);
  process.exit(1);
});
