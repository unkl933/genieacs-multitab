#!/usr/bin/env bash
# Restore file/configuration state from an install.sh backup.
# Database archive is intentionally NOT restored automatically.
set -Eeuo pipefail

if [[ "$EUID" -ne 0 ]]; then
  echo "Jalankan dengan sudo: sudo bash $0 /var/backups/genieacs-allinone-..." >&2
  exit 1
fi
backup_dir="${1:-}"
if [[ -z "$backup_dir" || ! -d "$backup_dir" ]]; then
  echo "Gunakan direktori backup yang benar sebagai argumen pertama." >&2
  exit 1
fi
backup_dir="$(realpath "$backup_dir")"
case "$backup_dir" in
  /var/backups/genieacs-allinone-*) ;;
  *) echo "Ditolak: backup harus berada di /var/backups/genieacs-allinone-*." >&2; exit 1 ;;
esac
manifest="$backup_dir/manifest.tsv"
metadata="$backup_dir/metadata"
state_file="$backup_dir/service-state"
[[ -s "$manifest" && -s "$metadata" && -s "$state_file" ]] || {
  echo "Backup tidak memiliki manifest/metadata/service-state lengkap. Tidak ada perubahan." >&2
  exit 1
}
g_dir="$(sed -n 's/^GENIEACS_DIR=//p' "$metadata" | head -n1)"
[[ -n "$g_dir" && "$g_dir" == /* && -d "$g_dir" ]] || {
  echo "Direktori GenieACS pada metadata tidak valid. Tidak ada perubahan." >&2
  exit 1
}

echo "Backup : $backup_dir"
echo "GenieACS: $g_dir"
echo "PERHATIAN: rollback ini memulihkan file dan service, bukan mengembalikan database."
read -r -p "Ketik ROLLBACK untuk melanjutkan: " confirm
[[ "$confirm" == "ROLLBACK" ]] || { echo "Dibatalkan."; exit 0; }

restore_item() {
  local key="$1" state="$2" rel="$3" target=""
  case "$key" in
    genieacs:integrated-api.js|genieacs:public/app.js|genieacs:public/app.css|genieacs:public/bot.html|genieacs:public/peta.html|genieacs:public/mywifi.html|genieacs:public/donasi.html|genieacs:public/voice.html|genieacs:bin/genieacs-ui) target="$g_dir/${key#genieacs:}" ;;
    config:genieacs.env) target="/opt/genieacs/genieacs.env" ;;
    service:whatsapp) target="/etc/systemd/system/genieacs-whatsapp.service" ;;
    dropin:ui-token) target="/etc/systemd/system/genieacs-ui.service.d/agent-token.conf" ;;
    cli:set-bot) target="/usr/local/bin/set-bot" ;;
    agent:whatsapp-bot.mjs|agent:waLidStore.mjs|agent:package.json|agent:package-lock.json|agent:set-bot.py|agent:whatsapp.env|agent:node_modules) target="/opt/genieacs-agent/${key#agent:}" ;;
    *) echo "Key manifest tidak dikenal: $key" >&2; return 1 ;;
  esac
  case "$key" in
    genieacs:integrated-api.js|genieacs:public/app.js|genieacs:public/app.css|genieacs:public/bot.html|genieacs:public/peta.html|genieacs:public/mywifi.html|genieacs:public/donasi.html|genieacs:public/voice.html|genieacs:bin/genieacs-ui) [[ "$rel" == "${key#genieacs:}" ]] || return 1 ;;
    config:genieacs.env) [[ "$rel" == "genieacs.env" ]] || return 1 ;;
    service:whatsapp) [[ "$rel" == "genieacs-whatsapp.service" ]] || return 1 ;;
    dropin:ui-token) [[ "$rel" == "genieacs-ui.service.d/agent-token.conf" ]] || return 1 ;;
    cli:set-bot) [[ "$rel" == "set-bot" ]] || return 1 ;;
    agent:whatsapp-bot.mjs|agent:waLidStore.mjs|agent:package.json|agent:package-lock.json|agent:set-bot.py|agent:whatsapp.env|agent:node_modules) [[ "$rel" == "agent/${key#agent:}" ]] || return 1 ;;
  esac
  if [[ "$state" == "PRESENT" ]]; then
    [[ -e "$backup_dir/$rel" || -L "$backup_dir/$rel" ]] || {
      echo "File backup hilang: $rel" >&2; return 1;
    }
    mkdir -p "$(dirname "$target")"
    rm -rf "$target"
    cp -a "$backup_dir/$rel" "$target"
    echo "[RESTORE] $target"
  elif [[ "$state" == "ABSENT" ]]; then
    rm -rf "$target"
    echo "[REMOVE] $target (sebelumnya tidak ada)"
  else
    echo "Status manifest tidak dikenal: $state" >&2
    return 1
  fi
}
while IFS='|' read -r state key rel; do
  [[ -n "$state" && -n "$key" && -n "$rel" ]] || {
    echo "Baris manifest tidak valid. Berhenti." >&2; exit 1;
  }
  restore_item "$key" "$state" "$rel"
done < "$manifest"

whatsapp_enabled="$(sed -n 's/^whatsapp_enabled=//p' "$state_file" | head -n1)"
whatsapp_active="$(sed -n 's/^whatsapp_active=//p' "$state_file" | head -n1)"
ui_active="$(sed -n 's/^ui_active=//p' "$state_file" | head -n1)"
systemctl daemon-reload
if [[ "$whatsapp_enabled" == "enabled" || "$whatsapp_enabled" == "enabled-runtime" ]]; then
  systemctl enable genieacs-whatsapp.service
else
  systemctl disable genieacs-whatsapp.service 2>/dev/null || true
fi
if [[ "$whatsapp_active" == "active" ]]; then
  systemctl restart genieacs-whatsapp.service
else
  systemctl stop genieacs-whatsapp.service 2>/dev/null || true
fi
if [[ "$ui_active" == "active" ]]; then
  systemctl restart genieacs-ui.service
fi
echo
echo "Rollback file/config selesai."
echo "Database tidak di-restore atau dihapus. Arsip MongoDB tetap tersimpan di:"
echo "  $backup_dir/genieacs.archive.gz"
echo "Uji restore arsip hanya ke database/instance MongoDB terisolasi; jangan gunakan --drop pada database produksi."
