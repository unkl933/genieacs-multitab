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
backup_dir="$(realpath -e "$backup_dir")"
case "$backup_dir" in
  /var/backups/genieacs-allinone-*) ;;
  *) echo "Ditolak: backup harus berada di /var/backups/genieacs-allinone-*." >&2; exit 1 ;;
esac
[[ -d "$backup_dir" && ! -L "$backup_dir" ]] || {
  echo "Direktori backup tidak valid. Tidak ada perubahan." >&2; exit 1;
}
manifest="$backup_dir/manifest.tsv"
metadata="$backup_dir/metadata"
state_file="$backup_dir/service-state"
directories_file="$backup_dir/directories.tsv"
[[ -s "$manifest" && -s "$metadata" && -s "$state_file" && -s "$directories_file" ]] || {
  echo "Backup tidak memiliki manifest/metadata/service-state lengkap. Tidak ada perubahan." >&2
  exit 1
}
g_dir="$(sed -n 's/^GENIEACS_DIR=//p' "$metadata" | head -n1)"
case "$g_dir" in
  /usr/lib/node_modules/genieacs|/usr/local/lib/node_modules/genieacs|/opt/genieacs) ;;
  *) echo "Direktori GenieACS di luar allowlist. Tidak ada perubahan." >&2; exit 1 ;;
esac
[[ -d "$g_dir" && ! -L "$g_dir" && -d "$g_dir/public" && ! -L "$g_dir/public" && -d "$g_dir/bin" && ! -L "$g_dir/bin" && -f "$g_dir/bin/genieacs-ui" ]] || {
  echo "Direktori GenieACS pada metadata tidak valid. Tidak ada perubahan." >&2
  exit 1
}

echo "Backup : $backup_dir"
echo "GenieACS: $g_dir"
echo "PERHATIAN: rollback ini memulihkan file dan service, bukan mengembalikan database."

validate_item() {
  local key="$1" state="$2" rel="$3" expected=""
  case "$key" in
    genieacs:integrated-api.js|genieacs:public/app.js|genieacs:public/app.css|genieacs:public/bot.html|genieacs:public/peta.html|genieacs:public/mywifi.html|genieacs:public/donasi.html|genieacs:public/voice.html|genieacs:bin/genieacs-ui|genieacs:bin/genieacs-ui.server-compat.bak|genieacs:bin/genieacs-ui.server-compat.tmp) expected="${key#genieacs:}" ;;
    config:genieacs.env) expected="genieacs.env" ;;
    service:whatsapp) expected="genieacs-whatsapp.service" ;;
    dropin:ui-token) expected="genieacs-ui.service.d/agent-token.conf" ;;
    cli:set-bot) expected="set-bot" ;;
    agent:whatsapp-bot.mjs|agent:waLidStore.mjs|agent:package.json|agent:package-lock.json|agent:set-bot.py|agent:whatsapp.env|agent:node_modules|agent:ui-deps) expected="agent/${key#agent:}" ;;
    *) echo "Key manifest tidak dikenal: $key" >&2; return 1 ;;
  esac
  [[ "$rel" == "$expected" ]] || {
    echo "Path manifest tidak cocok untuk $key: $rel" >&2; return 1;
  }
  case "$state" in
    PRESENT)
      [[ -e "$backup_dir/$rel" || -L "$backup_dir/$rel" ]] || {
        echo "File backup hilang: $rel" >&2; return 1;
      }
      ;;
    ABSENT) ;;
    *) echo "Status manifest tidak dikenal: $state" >&2; return 1 ;;
  esac
}
restore_item() {
  local key="$1" state="$2" rel="$3" target=""
  case "$key" in
    genieacs:*) target="$g_dir/${key#genieacs:}" ;;
    config:genieacs.env) target="/opt/genieacs/genieacs.env" ;;
    service:whatsapp) target="/etc/systemd/system/genieacs-whatsapp.service" ;;
    dropin:ui-token) target="/etc/systemd/system/genieacs-ui.service.d/agent-token.conf" ;;
    cli:set-bot) target="/usr/local/bin/set-bot" ;;
    agent:*) target="/opt/genieacs-agent/${key#agent:}" ;;
  esac
  if [[ "$state" == "PRESENT" ]]; then
    mkdir -p "$(dirname "$target")"
    rm -rf "$target"
    cp -a "$backup_dir/$rel" "$target"
    echo "[RESTORE] $target"
  else
    rm -rf "$target"
    echo "[REMOVE] $target (sebelumnya tidak ada)"
  fi
}

# Validasi metadata direktori; hanya dua lokasi induk yang boleh dipulihkan.
declare -A directory_states=()
while IFS='|' read -r state key uid gid mode extra; do
  [[ -n "$state" && -n "$key" && -z "${extra:-}" ]] || {
    echo "Baris directories.tsv tidak valid. Tidak ada perubahan." >&2; exit 1;
  }
  case "$key" in agent-root|ui-dropin-dir) ;; *) echo "Key direktori tidak dikenal: $key" >&2; exit 1 ;; esac
  [[ -z "${directory_states[$key]+x}" ]] || { echo "Key direktori duplikat: $key" >&2; exit 1; }
  case "$state" in
    PRESENT)
      [[ "$uid" =~ ^[0-9]+$ && "$gid" =~ ^[0-9]+$ && "$mode" =~ ^[0-7]{3,4}$ ]] || {
        echo "Metadata permission direktori tidak valid: $key" >&2; exit 1;
      }
      directory_states["$key"]="PRESENT|$uid|$gid|$mode"
      ;;
    ABSENT)
      [[ -z "$uid" && -z "$gid" && -z "$mode" ]] || { echo "Metadata ABSENT tidak valid: $key" >&2; exit 1; }
      directory_states["$key"]="ABSENT"
      ;;
    *) echo "Status direktori tidak dikenal: $state" >&2; exit 1 ;;
  esac
done < "$directories_file"
[[ -n "${directory_states[agent-root]+x}" && -n "${directory_states[ui-dropin-dir]+x}" ]] || {
  echo "Metadata direktori tidak lengkap. Tidak ada perubahan." >&2; exit 1;
}

# Validasi seluruh manifest dan status service sebelum menyentuh file produksi.
# Duplikat key dapat membuat satu target dipulihkan/dihapus lebih dari sekali.
declare -A manifest_keys=()
while IFS='|' read -r state key rel extra; do
  [[ -n "$state" && -n "$key" && -n "$rel" && -z "${extra:-}" ]] || {
    echo "Baris manifest tidak valid. Tidak ada perubahan." >&2; exit 1;
  }
  [[ -z "${manifest_keys[$key]+x}" ]] || {
    echo "Key manifest duplikat: $key. Tidak ada perubahan." >&2; exit 1;
  }
  manifest_keys["$key"]=1
  validate_item "$key" "$state" "$rel" || exit 1
done < "$manifest"

# Reject symlinked parent directories before any rm/cp operation. A symlink
# in a parent could redirect restoration outside the fixed allowlisted paths.
assert_no_symlink_parents() {
  local path="$1" parent
  parent="$(dirname "$path")"
  while [[ "$parent" != "/" ]]; do
    [[ ! -L "$parent" ]] || {
      echo "Menolak parent path berupa symlink: $parent. Tidak ada perubahan." >&2
      return 1
    }
    parent="$(dirname "$parent")"
  done
}
for path in \
  "$g_dir/integrated-api.js" "$g_dir/public/app.js" "$g_dir/public/app.css" \
  "$g_dir/public/bot.html" "$g_dir/public/peta.html" "$g_dir/public/mywifi.html" \
  "$g_dir/public/donasi.html" "$g_dir/public/voice.html" "$g_dir/bin/genieacs-ui" \
  "/opt/genieacs/genieacs.env" "/etc/systemd/system/genieacs-whatsapp.service" \
  "/etc/systemd/system/genieacs-ui.service.d/agent-token.conf" "/usr/local/bin/set-bot" \
  "/opt/genieacs-agent/whatsapp-bot.mjs" "/opt/genieacs-agent/waLidStore.mjs" \
  "/opt/genieacs-agent/package.json" "/opt/genieacs-agent/package-lock.json" \
  "/opt/genieacs-agent/set-bot.py" "/opt/genieacs-agent/whatsapp.env" \
  "/opt/genieacs-agent/node_modules" "/opt/genieacs-agent/ui-deps"; do
  assert_no_symlink_parents "$path" || exit 1
done
for dir in /opt/genieacs-agent /etc/systemd/system/genieacs-ui.service.d; do
  [[ ! -L "$dir" ]] || {
    echo "Menolak direktori target berupa symlink: $dir. Tidak ada perubahan." >&2
    exit 1
  }
done

restore_directory_state() {
  local key="$1" target="$2" state
  state="${directory_states[$key]}"
  if [[ "$state" == "ABSENT" ]]; then
    [[ ! -L "$target" ]] || { echo "Menolak direktori target berupa symlink: $target" >&2; return 1; }
    if [[ -d "$target" ]]; then
      if rmdir "$target" 2>/dev/null; then
        echo "[REMOVE DIR] $target (sebelumnya tidak ada)"
      else
        # Pertahankan data baru yang dibuat setelah instalasi, misalnya sesi Baileys.
        echo "[WARN] $target tetap ada karena tidak kosong; isi baru dipertahankan." >&2
      fi
    else
      echo "[REMOVE DIR] $target (sudah tidak ada)"
    fi
  else
    [[ ! -L "$target" ]] || { echo "Menolak direktori target berupa symlink: $target" >&2; return 1; }
    local uid gid mode
    IFS='|' read -r _ uid gid mode <<< "$state"
    mkdir -p "$target"
    chown "$uid:$gid" "$target"
    chmod "$mode" "$target"
    echo "[RESTORE DIR] $target (uid=$uid gid=$gid mode=$mode)"
  fi
}

whatsapp_enabled_check="$(sed -n 's/^whatsapp_enabled=//p' "$state_file" | head -n1)"
whatsapp_active_check="$(sed -n 's/^whatsapp_active=//p' "$state_file" | head -n1)"
ui_active_check="$(sed -n 's/^ui_active=//p' "$state_file" | head -n1)"
case "$whatsapp_enabled_check" in enabled|enabled-runtime|disabled|static|indirect|masked|masked-runtime|generated|transient|alias|linked|linked-runtime|not-found|"") ;; *) echo "Status WhatsApp tidak valid." >&2; exit 1 ;; esac
case "$whatsapp_active_check" in active|reloading|inactive|failed|activating|deactivating|maintenance|refreshing|unknown|"") ;; *) echo "Status WhatsApp aktif tidak valid." >&2; exit 1 ;; esac
case "$ui_active_check" in active|reloading|inactive|failed|activating|deactivating|maintenance|refreshing|"") ;; *) echo "Status UI tidak valid." >&2; exit 1 ;; esac
[[ -s "$backup_dir/genieacs.archive.gz" ]] || {
  echo "Arsip MongoDB tidak ditemukan/kosong. Tidak ada perubahan." >&2; exit 1;
}

echo "Validasi manifest selesai; belum ada file yang diubah."
if [[ "${GENIEACS_ROLLBACK_CONFIRM:-}" == "ROLLBACK" ]]; then
  confirm=ROLLBACK
else
  read -r -p "Ketik ROLLBACK untuk melanjutkan: " confirm
fi
[[ "$confirm" == "ROLLBACK" ]] || { echo "Dibatalkan."; exit 0; }

while IFS='|' read -r state key rel; do
  restore_item "$key" "$state" "$rel"
done < "$manifest"
restore_directory_state "agent-root" /opt/genieacs-agent
restore_directory_state "ui-dropin-dir" /etc/systemd/system/genieacs-ui.service.d

whatsapp_enabled="$(sed -n 's/^whatsapp_enabled=//p' "$state_file" | head -n1)"
whatsapp_active="$(sed -n 's/^whatsapp_active=//p' "$state_file" | head -n1)"
ui_active="$(sed -n 's/^ui_active=//p' "$state_file" | head -n1)"
systemctl daemon-reload
case "$whatsapp_enabled" in
  masked) systemctl mask genieacs-whatsapp.service ;;
  masked-runtime) systemctl mask --runtime genieacs-whatsapp.service ;;
  enabled) systemctl enable genieacs-whatsapp.service ;;
  enabled-runtime) systemctl enable --runtime genieacs-whatsapp.service ;;
  disabled) systemctl disable genieacs-whatsapp.service 2>/dev/null || true ;;
  *) : ;;
esac
if [[ "$whatsapp_active" == "active" ]]; then
  systemctl restart genieacs-whatsapp.service
else
  systemctl stop genieacs-whatsapp.service 2>/dev/null || true
fi
if [[ "$ui_active" == "active" ]]; then
  systemctl restart genieacs-ui.service
else
  systemctl stop genieacs-ui.service 2>/dev/null || true
fi
echo
echo "Rollback file/config selesai."
echo "Database tidak di-restore atau dihapus. Arsip MongoDB tetap tersimpan di:"
echo "  $backup_dir/genieacs.archive.gz"
echo "Uji restore arsip hanya ke database/instance MongoDB terisolasi; jangan gunakan --drop pada database produksi."
