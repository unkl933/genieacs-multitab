const fs = require('fs');
const path = require('path');

const EXPECTED_GENIEACS_VERSION = '1.2.16+26032938e9';
const APPLY = process.argv.includes('--apply');

function patchUi(genieacsDir) {
  const packagePath = path.join(genieacsDir, 'package.json');
  const binUiPath = path.join(genieacsDir, 'bin', 'genieacs-ui');

  if (!fs.existsSync(packagePath) || !fs.existsSync(binUiPath)) {
    throw new Error('Instalasi GenieACS tidak lengkap: package.json atau bin/genieacs-ui tidak ditemukan.');
  }

  const pkg = JSON.parse(fs.readFileSync(packagePath, 'utf8'));
  if (pkg.version !== EXPECTED_GENIEACS_VERSION) {
    throw new Error(
      `Versi GenieACS ${pkg.version} tidak didukung patch ini. Target yang diverifikasi: ${EXPECTED_GENIEACS_VERSION}. Tidak ada file yang diubah.`
    );
  }

  const original = fs.readFileSync(binUiPath, 'utf8');
  const alreadyPatched = original.includes('integrated-api.js') || original.includes('integratedRouter');
  // GenieACS 1.2.16 bundles the UI router as Se and mounts it into Koa app ie.
  // The observed production anchor is Se.use(...), not _e.use(...).
  const targetAnchor = 'Se.use("/api",$r.routes(),$r.allowedMethods());';
  const occurrences = original.split(targetAnchor).length - 1;

  if (alreadyPatched) {
    // Earlier builds preserved a restrictive 0700 mode from the original
    // npm executable. The systemd service runs as "genieacs", not root.
    if (APPLY) fs.chmodSync(binUiPath, 0o755);
    console.log('[Skip] Router integrasi sudah terdeteksi pada bin/genieacs-ui.');
    return;
  }

  if (occurrences !== 1) {
    throw new Error(
      `Anchor router /api harus ditemukan tepat satu kali; ditemukan ${occurrences}. Patch dibatalkan tanpa perubahan.`
    );
  }

  if (!APPLY) {
    console.log('[Dry run] GenieACS 1.2.16+26032938e9 cocok dan anchor router Se /api ditemukan tepat satu kali.');
    console.log('Tidak ada file yang diubah. Jalankan kembali dengan --apply setelah backup dan pemeriksaan.');
    return;
  }

  const backupPath = `${binUiPath}.server-compat.bak`;
  if (!fs.existsSync(backupPath)) {
    fs.copyFileSync(binUiPath, backupPath, fs.constants.COPYFILE_EXCL);
    console.log(`[Backup] Salinan asli disimpan di: ${backupPath}`);
  } else {
    console.log(`[Backup] Backup sudah ada; tidak ditimpa: ${backupPath}`);
  }

  const hook = `try{const path=require("path");const integratedRouter=require(path.resolve(__dirname,"../integrated-api.js"));Se.use(integratedRouter.routes());Se.use(integratedRouter.allowedMethods());console.log("[Integrated All-in-One] Router berhasil dimuat ke genieacs-ui!");}catch(e){console.error("[Integrated All-in-One] Error loading router:",e);}`;
  let updated = original.replace(targetAnchor, `${hook}${targetAnchor}`);

  // Cache-busting is limited to the app.js script reference.
  if (!updated.includes('Date.now()')) {
    const msRegex = /var\s+Ms\s*=\s*['"]app\.js\?v=[^'"]+['"];/;
    if (msRegex.test(updated)) {
      updated = updated.replace(msRegex, 'var Ms="app.js?v=" + Date.now();');
    }
  }

  const mode = fs.statSync(binUiPath).mode;
  const tempPath = `${binUiPath}.server-compat.tmp`;
  fs.writeFileSync(tempPath, updated, { encoding: 'utf8', mode });
  fs.renameSync(tempPath, binUiPath);
  // The patched executable must remain runnable by the genieacs service user.
  fs.chmodSync(binUiPath, 0o755);
  console.log('[Sukses] Patch UI GenieACS 1.2.16 diterapkan secara atomik pada router Se.');
}

const targetDir = process.argv.find((arg, index) => index > 1 && !arg.startsWith('--')) || '/usr/lib/node_modules/genieacs';
try {
  patchUi(targetDir);
} catch (e) {
  console.error('[Error patch-ui]:', e.message);
  process.exit(1);
}
