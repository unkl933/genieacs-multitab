#!/usr/bin/env bash
# End-to-end failure-injection test for install.sh. Every absolute production
# path is redirected into a disposable tree and every host service/tool is stubbed.
set -Eeuo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
sandbox="$tmp/root"
repo_copy="$tmp/repo"
fakebin="$tmp/fakebin"
mkdir -p "$sandbox"/{usr/lib/node_modules/genieacs/{public,bin,node_modules/mongodb},opt/genieacs,var/backups,etc/systemd/system,usr/local/bin} "$repo_copy" "$fakebin"
cp -a "$repo_root/." "$repo_copy/"
g_dir="$sandbox/usr/lib/node_modules/genieacs"
printf '{"version":"1.2.16+26032938e9"}\n' > "$g_dir/package.json"
printf '%s\n' 'const ie={};const Se={};Se.use("/api",$r.routes(),$r.allowedMethods());ie.use(Se.routes());' > "$g_dir/bin/genieacs-ui"
chmod 755 "$g_dir/bin/genieacs-ui"
printf 'old-integrated-api\n' > "$g_dir/integrated-api.js"
for f in app.js app.css bot.html peta.html mywifi.html donasi.html voice.html; do printf 'old-%s\n' "$f" > "$g_dir/public/$f"; done
printf 'pre-existing-ui-backup\n' > "$g_dir/bin/genieacs-ui.server-compat.bak"
printf 'KEEP_ME=original\n' > "$sandbox/opt/genieacs/genieacs.env"
chmod 600 "$sandbox/opt/genieacs/genieacs.env"
# Rewrite only the disposable copies; placeholder order prevents prefix collisions.
rewrite_paths() {
  sed \
    -e 's|/opt/genieacs-agent|@@AGENT@@|g' \
    -e 's|/opt/genieacs|@@OPTGENIE@@|g' \
    -e 's|/usr/local/lib/node_modules/genieacs|@@GENIEACS_LOCAL@@|g' \
    -e 's|/usr/lib/node_modules/genieacs|@@GENIEACS@@|g' \
    -e 's|/etc/systemd/system|@@SYSTEMD@@|g' \
    -e 's|/usr/local/bin|@@LOCALBIN@@|g' \
    -e 's|/var/backups|@@BACKUPS@@|g' \
    -e "s|@@AGENT@@|$sandbox/opt/genieacs-agent|g" \
    -e "s|@@OPTGENIE@@|$sandbox/opt/genieacs|g" \
    -e "s|@@GENIEACS_LOCAL@@|$sandbox/usr/local/lib/node_modules/genieacs|g" \
    -e "s|@@GENIEACS@@|$sandbox/usr/lib/node_modules/genieacs|g" \
    -e "s|@@SYSTEMD@@|$sandbox/etc/systemd/system|g" \
    -e "s|@@LOCALBIN@@|$sandbox/usr/local/bin|g" \
    -e "s|@@BACKUPS@@|$sandbox/var/backups|g" "$1" > "$2"
}
rewrite_paths "$repo_root/install.sh" "$repo_copy/install.sh"
rewrite_paths "$repo_root/scripts/rollback-upgrade.sh" "$repo_copy/scripts/rollback-upgrade.sh"
chmod +x "$repo_copy/install.sh" "$repo_copy/scripts/rollback-upgrade.sh"
REAL_NODE="$(command -v node)"
export SANDBOX_ROOT="$sandbox" SANDBOX_REPO="$repo_copy" REAL_NODE SYSTEMCTL_LOG="$tmp/systemctl.log"
cat > "$fakebin/which" <<'FAKE'
#!/usr/bin/env bash
if [[ "${1:-}" == "genieacs-ui" ]]; then printf '%s\n' "$SANDBOX_ROOT/usr/lib/node_modules/genieacs/bin/genieacs-ui"; exit 0; fi
exit 1
FAKE
cat > "$fakebin/node" <<'FAKE'
#!/usr/bin/env bash
if [[ "${1:-}" == "$SANDBOX_REPO/files/seed-mongo.js" ]]; then exit 0; fi
exec "$REAL_NODE" "$@"
FAKE
cat > "$fakebin/mongodump" <<'FAKE'
#!/usr/bin/env bash
config=""
for arg in "$@"; do
  case "$arg" in
    --config=*) config="${arg#--config=}" ;;
    --archive=*) printf 'isolated-test-archive\\n' > "${arg#--archive=}" ;;
  esac
done
# Fixture has no MongoDB URI; verify the documented GenieACS 1.2.16 default.
grep -Fq 'mongodb://127.0.0.1/genieacs' "$config" || exit 44
FAKE
cat > "$fakebin/mongorestore" <<'FAKE'
#!/usr/bin/env bash
exit 0
FAKE
cat > "$fakebin/npm" <<'FAKE'
#!/usr/bin/env bash
# Toggle an early dependency-install failure for the second scenario.
[[ "${FAIL_NPM:-0}" != 1 ]] || exit 43
exit 0
FAKE
cat > "$fakebin/systemctl" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$SYSTEMCTL_LOG"
case "$1 ${2:-}" in
  "is-enabled genieacs-whatsapp.service") echo disabled ;;
  "is-active genieacs-whatsapp.service") echo inactive ;;
  "is-active genieacs-ui.service") echo active ;;
  "restart genieacs-whatsapp.service") [[ "${FAIL_WA_RESTART:-1}" != 1 ]] || exit 42 ;;
esac
exit 0
FAKE
cat > "$fakebin/id" <<'FAKE'
#!/usr/bin/env bash
[[ "${1:-}" == "genieacs" ]]
FAKE
cat > "$fakebin/chown" <<'FAKE'
#!/usr/bin/env bash
exit 0
FAKE
cat > "$fakebin/hostname" <<'FAKE'
#!/usr/bin/env bash
echo 127.0.0.1
FAKE
chmod +x "$fakebin/"*
export PATH="$fakebin:$PATH"

export FAIL_NPM=0 FAIL_WA_RESTART=1
set +e
bash "$repo_copy/install.sh" --upgrade >"$tmp/install.out" 2>&1
status=$?
set -e
if [[ "$status" -eq 0 ]]; then
  cat "$tmp/install.out" >&2
  echo "FAIL: injected service restart failure did not fail the installer" >&2
  exit 1
fi
grep -q 'Menjalankan rollback file/service' "$tmp/install.out"
grep -q 'Rollback file/config selesai' "$tmp/install.out"

# Every target changed before the injected failure must match its original state.
grep -qx 'old-integrated-api' "$g_dir/integrated-api.js"
grep -qx 'old-app.js' "$g_dir/public/app.js"
grep -qx 'old-app.css' "$g_dir/public/app.css"
grep -qx 'old-bot.html' "$g_dir/public/bot.html"
grep -qx 'old-peta.html' "$g_dir/public/peta.html"
grep -qx 'old-mywifi.html' "$g_dir/public/mywifi.html"
grep -qx 'old-donasi.html' "$g_dir/public/donasi.html"
grep -qx 'old-voice.html' "$g_dir/public/voice.html"
grep -qx 'pre-existing-ui-backup' "$g_dir/bin/genieacs-ui.server-compat.bak"
grep -q 'Se.use("/api",$r.routes(),$r.allowedMethods());' "$g_dir/bin/genieacs-ui"
grep -q '^KEEP_ME=original$' "$sandbox/opt/genieacs/genieacs.env"
! grep -q '^GENIEACS_AGENT_API_TOKEN=' "$sandbox/opt/genieacs/genieacs.env"
test ! -e "$g_dir/bin/genieacs-ui.server-compat.tmp"
test ! -e "$sandbox/opt/genieacs-agent"
test ! -e "$sandbox/etc/systemd/system/genieacs-ui.service.d"
test ! -e "$sandbox/etc/systemd/system/genieacs-whatsapp.service"
grep -q 'stop genieacs-whatsapp.service' "$SYSTEMCTL_LOG"
grep -q 'restart genieacs-ui.service' "$SYSTEMCTL_LOG"

# Second failure point: fail the first isolated npm install immediately after
# the UI patch. This validates the earlier rollback boundary independently.
export FAIL_NPM=1 FAIL_WA_RESTART=0
: > "$SYSTEMCTL_LOG"
set +e
bash "$repo_copy/install.sh" --upgrade >"$tmp/install-early.out" 2>&1
early_status=$?
set -e
[[ "$early_status" -ne 0 ]]
grep -q 'Menjalankan rollback file/service' "$tmp/install-early.out"
grep -q 'Rollback file/config selesai' "$tmp/install-early.out"
grep -qx 'old-integrated-api' "$g_dir/integrated-api.js"
grep -qx 'old-app.js' "$g_dir/public/app.js"
grep -q 'Se.use("/api",$r.routes(),$r.allowedMethods());' "$g_dir/bin/genieacs-ui"
grep -qx 'pre-existing-ui-backup' "$g_dir/bin/genieacs-ui.server-compat.bak"
test ! -e "$g_dir/bin/genieacs-ui.server-compat.tmp"
test ! -e "$sandbox/opt/genieacs-agent"
test ! -e "$sandbox/etc/systemd/system/genieacs-ui.service.d"
grep -q '^KEEP_ME=original$' "$sandbox/opt/genieacs/genieacs.env"
! grep -q 'mongodb://' "$tmp/install-early.out"
! grep -q 'mongodb://' "$tmp/install.out"

# Both private backups remain, but temporary credential configs are removed.
backup_count="$(find "$sandbox/var/backups" -mindepth 1 -maxdepth 1 -type d -name 'genieacs-allinone-*' | wc -l)"
[[ "$backup_count" -eq 2 ]]
while IFS= read -r backup; do test ! -e "$backup/mongodump.yml"; done < <(find "$sandbox/var/backups" -mindepth 1 -maxdepth 1 -type d -name 'genieacs-allinone-*')
echo "PASS: injected failures at UI dependency install and WhatsApp service restart"
echo "      both triggered rollback; original files/configs/service state were restored."

# Finally exercise the successful upgrade path with every host-facing command
# stubbed. This confirms the transaction does not roll back a completed install.
export FAIL_NPM=0 FAIL_WA_RESTART=0
: > "$SYSTEMCTL_LOG"
set +e
bash "$repo_copy/install.sh" --upgrade >"$tmp/install-success.out" 2>&1
success_status=$?
set -e
if [[ "$success_status" -ne 0 ]]; then
  cat "$tmp/install-success.out" >&2
  echo "FAIL: isolated successful upgrade path returned $success_status" >&2
  exit 1
fi
grep -q 'INSTALASI / UPGRADE ALL-IN-ONE BERHASIL 100%' "$tmp/install-success.out"
grep -q 'integratedRouter' "$g_dir/bin/genieacs-ui"
test -s "$g_dir/integrated-api.js"
test -s "$sandbox/opt/genieacs-agent/whatsapp-bot.mjs"
test -s "$sandbox/opt/genieacs-agent/waLidStore.mjs"
test -s "$sandbox/etc/systemd/system/genieacs-whatsapp.service"
test -s "$sandbox/etc/systemd/system/genieacs-ui.service.d/agent-token.conf"
test -d "$sandbox/opt/genieacs-agent/ui-deps"
grep -q '^GENIEACS_AGENT_API_TOKEN=' "$sandbox/opt/genieacs-agent/whatsapp.env"
! grep -q '^GENIEACS_AGENT_API_TOKEN=' "$sandbox/opt/genieacs/genieacs.env"
test "$(stat -c '%a' "$sandbox/opt/genieacs-agent/whatsapp.env")" = 600
grep -q 'enable genieacs-whatsapp.service' "$SYSTEMCTL_LOG"
grep -q 'restart genieacs-whatsapp.service' "$SYSTEMCTL_LOG"
grep -q 'restart genieacs-ui' "$SYSTEMCTL_LOG"
! grep -q 'mongodb://' "$tmp/install-success.out"

# Three backups should remain for operator review; no temporary URI config remains.
backup_count="$(find "$sandbox/var/backups" -mindepth 1 -maxdepth 1 -type d -name 'genieacs-allinone-*' | wc -l)"
[[ "$backup_count" -eq 3 ]]
while IFS= read -r backup; do test ! -e "$backup/mongodump.yml"; done < <(find "$sandbox/var/backups" -mindepth 1 -maxdepth 1 -type d -name 'genieacs-allinone-*')
echo "PASS: two failure-injection rollbacks and one fully stubbed successful upgrade."
