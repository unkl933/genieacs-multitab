#!/usr/bin/env bash
# Read-only compatibility preflight for the existing GenieACS host.
# Run with: sudo bash scripts/preflight-server.sh
set -u

GENIEACS_BIN="$(command -v genieacs-ui 2>/dev/null || true)"
if [[ -n "$GENIEACS_BIN" ]]; then
  GENIEACS_BIN="$(readlink -f "$GENIEACS_BIN" 2>/dev/null || printf '%s' "$GENIEACS_BIN")"
  GENIEACS_DIR="$(dirname "$(dirname "$GENIEACS_BIN")")"
else
  GENIEACS_DIR="/usr/lib/node_modules/genieacs"
  GENIEACS_BIN="$GENIEACS_DIR/bin/genieacs-ui"
fi

echo "=== OS ==="
. /etc/os-release 2>/dev/null || true
printf 'PRETTY_NAME=%s\n' "${PRETTY_NAME:-unknown}"
uname -m

echo
echo "=== NODE / NPM ==="
node --version 2>&1 || true
npm --version 2>&1 || true

echo
echo "=== GENIEACS INSTALL ==="
printf 'GENIEACS_DIR=%s\n' "$GENIEACS_DIR"
if [[ -f "$GENIEACS_DIR/package.json" ]]; then
  node -e "const p=require(process.argv[1]); console.log('GENIEACS_VERSION='+p.version)" "$GENIEACS_DIR/package.json" 2>&1 || true
else
  echo "GenieACS package.json tidak ditemukan"
fi
if [[ -f "$GENIEACS_BIN" ]]; then
  echo "UI binary: ditemukan"
else
  echo "UI binary: TIDAK ditemukan"
fi

echo
echo "=== MONGODB DRIVER (RESOLUSI DARI GENIEACS) ==="
node - "$GENIEACS_DIR" <<'NODE'
const fs = require('fs');
const path = require('path');
const base = process.argv[2];
try {
  let dir = path.dirname(require.resolve('mongodb', { paths: [base] }));
  while (true) {
    const file = path.join(dir, 'package.json');
    if (fs.existsSync(file)) {
      const pkg = JSON.parse(fs.readFileSync(file, 'utf8'));
      if (pkg.name === 'mongodb') {
        console.log('MONGODB_DRIVER_VERSION=' + pkg.version);
        console.log('MONGODB_DRIVER_PATH=' + file);
        break;
      }
    }
    const parent = path.dirname(dir);
    if (parent === dir) throw new Error('mongodb package.json not found');
    dir = parent;
  }
} catch (err) {
  console.log('MONGODB_DRIVER=not-resolved (' + err.code + ')');
}
NODE

echo
echo "=== MONGODB SERVER ==="
if command -v mongod >/dev/null 2>&1; then
  mongod --version 2>&1 | sed -n '1,2p'
else
  echo "mongod tidak ditemukan"
fi

echo
echo "=== MONGODB DATABASE TOOLS (BACKUP PREREQUISITE) ==="
if command -v mongodump >/dev/null 2>&1; then
  mongodump --version 2>&1 | sed -n '1p'
else
  echo "MONGODUMP=missing (upgrade installer akan berhenti sebelum mengubah file produksi)"
fi

if command -v mongorestore >/dev/null 2>&1; then
  mongorestore --version 2>&1 | sed -n '1p'
else
  echo "MONGORESTORE=missing (upgrade installer akan berhenti sebelum mengubah file produksi)"
fi

echo
echo "=== SYSTEMD STATUS ==="
for service in mongod genieacs-cwmp genieacs-nbi genieacs-fs genieacs-ui; do
  printf '%-18s' "$service"
  systemctl is-active "$service" 2>/dev/null || true
done

echo
echo "=== LISTEN PORTS ==="
if command -v ss >/dev/null 2>&1; then
  ss -ltnp 2>/dev/null | grep -E ':(7547|7567|7557|3000)([[:space:]]|$)' || true
else
  echo "ss tidak tersedia"
fi

echo
echo "=== UI ROUTER PATCH ANCHORS (READ ONLY) ==="
if [[ -f "$GENIEACS_BIN" ]]; then
  exact='Se.use("/api",$r.routes(),$r.allowedMethods());'
  fallback='Se.get("/status",'
  exact_count="$(grep -Fo "$exact" "$GENIEACS_BIN" 2>/dev/null | wc -l | tr -d ' ')"
  fallback_count="$(grep -Fo "$fallback" "$GENIEACS_BIN" 2>/dev/null | wc -l | tr -d ' ')"
  printf 'Expected GenieACS 1.2.16 Se /api anchor occurrences: %s\n' "$exact_count"
  printf 'Se /status fallback occurrences: %s\n' "$fallback_count"
  if [[ "$exact_count" -eq 1 ]]; then
    echo "PATCH_ANCHOR=exact-match"
  elif [[ "$exact_count" -gt 1 ]]; then
    echo "PATCH_ANCHOR=ambiguous"
  elif [[ "$fallback_count" -eq 1 ]]; then
    echo "PATCH_ANCHOR=fallback-only (manual review required)"
  else
    echo "PATCH_ANCHOR=not-found"
  fi
  echo "UI binary backups:"
  ls -lah "$GENIEACS_BIN"*.bak 2>/dev/null || echo "Belum ada file backup"
else
  echo "Tidak dapat memeriksa anchor: UI binary tidak ditemukan"
fi

echo
echo "=== END ==="
echo "Pemeriksaan ini hanya membaca informasi. Tidak mengubah file, database, konfigurasi, atau service."
echo "JANGAN kirim isi /opt/genieacs/genieacs.env; script ini sengaja tidak membacanya."
