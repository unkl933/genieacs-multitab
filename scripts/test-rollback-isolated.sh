#!/usr/bin/env bash
# Disposable integration test for rollback-upgrade.sh. All absolute production
# paths in a temporary copy are redirected below a fresh mktemp root.
set -Eeuo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source_script="$repo_root/scripts/rollback-upgrade.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
root="$tmp/root"
mkdir -p "$root"/{usr/lib/node_modules/genieacs/public,usr/lib/node_modules/genieacs/bin,opt/genieacs-agent,opt/genieacs,etc/systemd/system,var/backups,usr/local/bin}
printf '#!/bin/sh\nexit 0\n' > "$root/usr/lib/node_modules/genieacs/bin/genieacs-ui"
chmod 755 "$root/usr/lib/node_modules/genieacs/bin/genieacs-ui"

# Redirect the rollback script's fixed production paths in a disposable copy.
sed \
  -e 's|/opt/genieacs-agent|@@AGENT@@|g' \
  -e 's|/opt/genieacs|@@OPTGENIE@@|g' \
  -e 's|/usr/lib/node_modules/genieacs|@@GENIEACS@@|g' \
  -e 's|/etc/systemd/system|@@SYSTEMD@@|g' \
  -e 's|/usr/local/bin|@@LOCALBIN@@|g' \
  -e 's|/var/backups|@@BACKUPS@@|g' \
  -e "s|@@AGENT@@|$root/opt/genieacs-agent|g" \
  -e "s|@@OPTGENIE@@|$root/opt/genieacs|g" \
  -e "s|@@GENIEACS@@|$root/usr/lib/node_modules/genieacs|g" \
  -e "s|@@SYSTEMD@@|$root/etc/systemd/system|g" \
  -e "s|@@LOCALBIN@@|$root/usr/local/bin|g" \
  -e "s|@@BACKUPS@@|$root/var/backups|g" \
  "$source_script" > "$tmp/rollback-test-copy.sh"

# systemctl is replaced with a logger; no host service can be touched.
mkdir -p "$tmp/fakebin"
cat > "$tmp/fakebin/systemctl" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$SYSTEMCTL_LOG"
FAKE
chmod +x "$tmp/fakebin/systemctl"
export SYSTEMCTL_LOG="$tmp/systemctl.log"
export PATH="$tmp/fakebin:$PATH"

backup="$root/var/backups/genieacs-allinone-test"
mkdir -p "$backup"/{agent,genieacs-ui.service.d}
printf 'GENIEACS_DIR=%s\n' "$root/usr/lib/node_modules/genieacs" > "$backup/metadata"
printf 'fixture-only-archive-bytes\n' > "$backup/genieacs.archive.gz"
printf 'whatsapp_enabled=disabled\nwhatsapp_active=inactive\nui_active=inactive\n' > "$backup/service-state"
printf 'PRESENT|agent-root|0|0|750\nABSENT|ui-dropin-dir|||\n' > "$backup/directories.tsv"

# Old files in backup; new versions currently exist at target paths.
printf 'old-api\n' > "$backup/integrated-api.js"
printf 'old-agent-env\n' > "$backup/agent/whatsapp.env"
printf 'old-service\n' > "$backup/genieacs-whatsapp.service"
printf 'old-cli\n' > "$backup/set-bot"
printf 'old-dropin\n' > "$backup/genieacs-ui.service.d/agent-token.conf"
printf 'PRESENT|genieacs:integrated-api.js|integrated-api.js\n' > "$backup/manifest.tsv"
printf 'PRESENT|agent:whatsapp.env|agent/whatsapp.env\n' >> "$backup/manifest.tsv"
printf 'PRESENT|service:whatsapp|genieacs-whatsapp.service\n' >> "$backup/manifest.tsv"
printf 'PRESENT|cli:set-bot|set-bot\n' >> "$backup/manifest.tsv"
printf 'ABSENT|dropin:ui-token|genieacs-ui.service.d/agent-token.conf\n' >> "$backup/manifest.tsv"
printf 'ABSENT|genieacs:public/bot.html|public/bot.html\n' >> "$backup/manifest.tsv"
printf 'ABSENT|agent:node_modules|agent/node_modules\n' >> "$backup/manifest.tsv"

mkdir -p "$root/opt/genieacs-agent" "$root/etc/systemd/system/genieacs-ui.service.d" "$root/etc/systemd/system"
printf 'new-api\n' > "$root/usr/lib/node_modules/genieacs/integrated-api.js"
printf 'new-agent-env\n' > "$root/opt/genieacs-agent/whatsapp.env"
printf 'new-service\n' > "$root/etc/systemd/system/genieacs-whatsapp.service"
printf 'new-cli\n' > "$root/usr/local/bin/set-bot"
printf 'new-dropin\n' > "$root/etc/systemd/system/genieacs-ui.service.d/agent-token.conf"
printf 'new-bot\n' > "$root/usr/lib/node_modules/genieacs/public/bot.html"
mkdir -p "$root/opt/genieacs-agent/node_modules"
touch "$root/opt/genieacs-agent/node_modules/new-session-data"
# Directory absent before install but now has new data: it must be preserved.
printf 'keep-session\n' > "$root/etc/systemd/system/genieacs-ui.service.d/new-generated-data"

printf 'ROLLBACK\n' | bash "$tmp/rollback-test-copy.sh" "$backup"

grep -qx 'old-api' "$root/usr/lib/node_modules/genieacs/integrated-api.js"
grep -qx 'old-agent-env' "$root/opt/genieacs-agent/whatsapp.env"
grep -qx 'old-service' "$root/etc/systemd/system/genieacs-whatsapp.service"
grep -qx 'old-cli' "$root/usr/local/bin/set-bot"
test ! -e "$root/etc/systemd/system/genieacs-ui.service.d/agent-token.conf"
test ! -e "$root/usr/lib/node_modules/genieacs/public/bot.html"
test ! -e "$root/opt/genieacs-agent/node_modules"
test -f "$root/etc/systemd/system/genieacs-ui.service.d/new-generated-data"
test "$(stat -c '%a' "$root/opt/genieacs-agent")" = 750
grep -q 'daemon-reload' "$SYSTEMCTL_LOG"
grep -q 'disable genieacs-whatsapp.service' "$SYSTEMCTL_LOG"
grep -q 'stop genieacs-ui.service' "$SYSTEMCTL_LOG"

# Duplicate manifest keys must be rejected before any target is changed.
printf 'new-api-again\\n' > "$root/usr/lib/node_modules/genieacs/integrated-api.js"
head -n1 "$backup/manifest.tsv" >> "$backup/manifest.tsv"
if printf 'ROLLBACK\\n' | bash "$tmp/rollback-test-copy.sh" "$backup" >"$tmp/duplicate.out" 2>&1; then
  echo "FAIL: duplicate manifest key unexpectedly accepted" >&2
  exit 1
fi
grep -q 'Key manifest duplikat' "$tmp/duplicate.out"
grep -qx 'new-api-again' "$root/usr/lib/node_modules/genieacs/integrated-api.js"
sed -i '$d' "$backup/manifest.tsv"

# Symlink parent must be rejected before confirmation or any restoration.
rm -rf "$root/etc/systemd/system/genieacs-ui.service.d"
ln -s "$tmp/outside" "$root/etc/systemd/system/genieacs-ui.service.d"
mkdir -p "$tmp/outside"
printf 'do-not-touch\n' > "$root/usr/lib/node_modules/genieacs/integrated-api.js"
if printf 'ROLLBACK\n' | bash "$tmp/rollback-test-copy.sh" "$backup" >"$tmp/symlink.out" 2>&1; then
  echo "FAIL: symlink parent unexpectedly accepted" >&2
  exit 1
fi
grep -q 'Menolak parent path berupa symlink' "$tmp/symlink.out"
grep -qx 'do-not-touch' "$root/usr/lib/node_modules/genieacs/integrated-api.js"
test ! -e "$tmp/outside/agent-token.conf"

echo "PASS: restore PRESENT, remove ABSENT, preserve new directory data,"
echo "      restore directory metadata, fake service-state calls, reject symlink parent."
