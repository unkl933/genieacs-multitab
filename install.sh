#!/usr/bin/env bash
# ==============================================================================
#  GENIEACS ALL-IN-ONE MULTITAB EDITION (PORT 3000 TERPADU)
#  Auto-Installer & Upgrader untuk Ubuntu, Debian, dan Armbian SBC / STB
#  (B860H, HG680P, Orange Pi, Raspberry Pi, PC Server & VPS Cloud)
#
#  Modul:
#   - Core TR-069 ACS (CWMP, NBI, FS, UI Port 3000)
#   - MongoDB 4.4 Universal (100% ARMv8 Bebas Illegal Instruction)
#   - MultiTabs (Summary, WAN, LAN, WLAN, USER, TR069, INFO)
#   - Tab INFO detail perangkat rapi & parameter AST live
#   - Bot AI Google Gemini & WhatsApp Baileys Gateway
#   - Peta Geospasial ODP & Jalur Dropcore Leaflet
#   - Portal Mandiri Pelanggan (MyWiFi)
#   - Halaman Donasi Pengembang
#
#  Dibuat & Dikembangkan oleh: ALIJAYA NET (WhatsApp: 081947215703)
# ==============================================================================

set -Eeuo pipefail

UPGRADE_BACKUP_DIR=""
UPGRADE_MUTATION_STARTED=0
TEMP_DUMP_CONFIG=""
cleanup_upgrade_temp() { if [[ -n "${TEMP_DUMP_CONFIG:-}" ]]; then rm -f -- "$TEMP_DUMP_CONFIG"; TEMP_DUMP_CONFIG=""; fi; }
on_upgrade_error() {
    local status="${1:-$?}"
    trap - ERR INT TERM
    cleanup_upgrade_temp
    if [[ "${UPGRADE_MUTATION_STARTED:-0}" == "1" && -n "${UPGRADE_BACKUP_DIR:-}" && -x "${SCRIPT_DIR}/scripts/rollback-upgrade.sh" ]]; then
        log_warn "Upgrade gagal setelah perubahan dimulai. Menjalankan rollback file/service dari backup privat..."
        GENIEACS_ROLLBACK_CONFIRM=ROLLBACK bash "${SCRIPT_DIR}/scripts/rollback-upgrade.sh" "$UPGRADE_BACKUP_DIR" || { echo "[FATAL] Rollback otomatis gagal. Backup: $UPGRADE_BACKUP_DIR" >&2; exit 90; }
    elif [[ -n "${UPGRADE_BACKUP_DIR:-}" && -d "${UPGRADE_BACKUP_DIR}" ]]; then
        # Before the first production write, an incomplete backup is disposable.
        rm -rf -- "$UPGRADE_BACKUP_DIR"
    fi
    exit "$status"
}
trap 'on_upgrade_error $?' ERR
trap 'on_upgrade_error 130' INT
trap 'on_upgrade_error 143' TERM
trap cleanup_upgrade_temp EXIT

# Warna Terminal
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m' # No Color

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || pwd)"
FILES_DIR="${SCRIPT_DIR}/files"

# Helper logging
log_info() { echo -e "${CYAN}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[OK]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; on_upgrade_error 1; }

check_root() {
    if [[ $EUID -ne 0 ]]; then
        log_error "Skrip ini harus dijalankan sebagai ROOT (Gunakan: sudo bash $0)."
    fi
}

get_server_ip() {
    local ip
    ip=$(hostname -I 2>/dev/null | awk '{print $1}')
    if [[ -z "$ip" ]]; then
        ip="127.0.0.1"
    fi
    echo "$ip"
}

detect_genieacs_dir() {
    local candidate
    candidate=$(which genieacs-ui 2>/dev/null || true)
    if [[ -n "$candidate" ]]; then
        local real_bin
        real_bin=$(readlink -f "$candidate" 2>/dev/null || echo "$candidate")
        local base_dir
        base_dir=$(dirname "$(dirname "$real_bin")")
        if [[ -d "${base_dir}/public" && -f "${base_dir}/bin/genieacs-ui" ]]; then
            echo "$base_dir"
            return
        fi
    fi

    # Fallback path umum
    for p in "/usr/lib/node_modules/genieacs" "/usr/local/lib/node_modules/genieacs" "/opt/genieacs"; do
        if [[ -d "${p}/public" && -f "${p}/bin/genieacs-ui" ]]; then
            echo "$p"
            return
        fi
    done

    echo ""
}

# ==============================================================================
#  FASE 1: FRESH INSTALL (DARI AWAL - KHUSUS SERVER BARU / ARMBIAN STB)
# ==============================================================================
install_fresh_server() {
    log_error "Mode --fresh dinonaktifkan pada branch server-compat. Gunakan installer fresh terpisah pada host baru yang benar-benar kosong."
}

# ==============================================================================
#  FASE 2: UPGRADE & INJEKSI ALL-IN-ONE (PORT 3000 TERPADU)
# ==============================================================================
upgrade_existing_server() {
    echo -e "\n${BOLD}${BLUE}╔══════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${BOLD}${BLUE}║       🚀 INJEKSI MODUL GENIEACS ALL-IN-ONE (PORT 3000)       ║${NC}"
    echo -e "${BOLD}${BLUE}╚══════════════════════════════════════════════════════════════╝${NC}"

    # 1. Deteksi direktori GenieACS
    local g_dir
    g_dir=$(detect_genieacs_dir)
    if [[ -z "$g_dir" ]]; then
        log_error "Direktori instalasi GenieACS tidak ditemukan! Pastikan GenieACS sudah terpasang via npm."
    fi
    log_info "Direktori GenieACS terdeteksi di: ${BOLD}${g_dir}${NC}"
    case "$g_dir" in
        /usr/lib/node_modules/genieacs|/usr/local/lib/node_modules/genieacs|/opt/genieacs) ;;
        *) log_error "Lokasi GenieACS di luar allowlist backup/rollback: $g_dir" ;;
    esac
    if [[ -L "$g_dir" || -L "$g_dir/public" || -L "$g_dir/bin" || -L /opt/genieacs-agent || -L /etc/systemd/system/genieacs-ui.service.d ]]; then
        log_error "Ditemukan symlink pada direktori target; hentikan agar backup/rollback tidak mengikuti path di luar allowlist."
    fi
    local target
    for target in \
      "$g_dir/integrated-api.js" "$g_dir/public/app.js" "$g_dir/public/app.css" \
      "$g_dir/public/bot.html" "$g_dir/public/peta.html" "$g_dir/public/mywifi.html" \
      "$g_dir/public/donasi.html" "$g_dir/public/voice.html" "$g_dir/bin/genieacs-ui" \
      "$g_dir/bin/genieacs-ui.server-compat.bak" "$g_dir/bin/genieacs-ui.server-compat.tmp" "/opt/genieacs/genieacs.env" \
      "/etc/systemd/system/genieacs-whatsapp.service" "/etc/systemd/system/genieacs-ui.service.d/agent-token.conf" \
      "/opt/genieacs-agent/whatsapp.env" \
      "/opt/genieacs-agent/whatsapp-bot.mjs" "/opt/genieacs-agent/waLidStore.mjs" \
      "/opt/genieacs-agent/package.json" "/opt/genieacs-agent/package-lock.json" \
      "/opt/genieacs-agent/set-bot.py" "/opt/genieacs-agent/node_modules" "/opt/genieacs-agent/ui-deps"; do
      [[ ! -L "$target" ]] || log_error "Target file/directory berupa symlink: $target. Tidak ada perubahan."
    done

    # set-bot dipasang installer sebagai symlink; izinkan hanya target resmi.
    if [[ -L /usr/local/bin/set-bot ]]; then
        local set_bot_target
        set_bot_target="$(readlink -f /usr/local/bin/set-bot 2>/dev/null || true)"
        [[ "$set_bot_target" == "/opt/genieacs-agent/set-bot.py" ]] || log_error "Symlink /usr/local/bin/set-bot mengarah ke target tidak dikenal: $set_bot_target"
    fi

    # Reject symlinked parent components as well as symlink leaves. A safe
    # filename beneath a redirected /opt, /etc/systemd, or /usr/local path
    # would otherwise still write outside the intended host directories.
    assert_no_symlink_parents() {
        local path="$1" parent
        parent="$(dirname "$path")"
        while [[ "$parent" != "/" ]]; do
            [[ ! -L "$parent" ]] || log_error "Parent target berupa symlink: $parent. Tidak ada perubahan."
            parent="$(dirname "$parent")"
        done
    }
    for target in \
      "$g_dir/integrated-api.js" "$g_dir/public/app.js" "$g_dir/public/app.css" \
      "$g_dir/public/bot.html" "$g_dir/public/peta.html" "$g_dir/public/mywifi.html" \
      "$g_dir/public/donasi.html" "$g_dir/public/voice.html" "$g_dir/bin/genieacs-ui" \
      "$g_dir/bin/genieacs-ui.server-compat.bak" "$g_dir/bin/genieacs-ui.server-compat.tmp" \
      "/opt/genieacs/genieacs.env" "/opt/genieacs-agent/whatsapp.env" \
      "/opt/genieacs-agent/whatsapp-bot.mjs" "/opt/genieacs-agent/waLidStore.mjs" \
      "/opt/genieacs-agent/package.json" "/opt/genieacs-agent/package-lock.json" \
      "/opt/genieacs-agent/set-bot.py" "/opt/genieacs-agent/node_modules" "/opt/genieacs-agent/ui-deps" \
      "/etc/systemd/system/genieacs-whatsapp.service" "/etc/systemd/system/genieacs-ui.service.d/agent-token.conf" \
      "/usr/local/bin/set-bot"; do
        assert_no_symlink_parents "$target"
    done

    # 2. Preflight ketat sebelum menyentuh file produksi.
    log_info "Memeriksa kompatibilitas GenieACS 1.2.16 dan anchor UI (dry-run)..."
    node "${FILES_DIR}/patch-ui.js" "${g_dir}" || log_error "Preflight UI gagal. Tidak ada file integrasi yang disalin."

    # Pastikan alat backup tersedia sebelum menyentuh instalasi produksi.
    command -v mongodump >/dev/null 2>&1 || log_error "mongodump tidak ditemukan. Pasang MongoDB Database Tools terlebih dahulu; tidak ada file produksi yang diubah."
    command -v mongorestore >/dev/null 2>&1 || log_error "mongorestore tidak ditemukan. Pasang MongoDB Database Tools terlebih dahulu; tidak ada file produksi yang diubah."
    if [[ ! -d "${g_dir}/node_modules/mongodb" ]]; then
        log_error "Driver mongodb tidak ditemukan. Tidak ada file integrasi yang disalin."
    fi

    # Buat backup privat file dan database sebelum perubahan apa pun.
    local backup_dir mongo_conn dump_config
    backup_dir=$(mktemp -d "/var/backups/genieacs-allinone-$(date +%Y%m%d-%H%M%S)-XXXXXX")
    umask 077
    chmod 700 "$backup_dir"
    # Keep the temporary backup path registered immediately. If any read-only
    # preflight/backup step fails, the ERR trap removes this incomplete folder.
    UPGRADE_BACKUP_DIR="$backup_dir"
    if [[ ! -f /opt/genieacs/genieacs.env ]]; then
        log_error "Environment GenieACS tidak ditemukan; backup database tidak dapat dibuat dengan aman."
    fi
    mongo_conn=$(grep "^GENIEACS_MONGODB_CONNECTION_URL=" /opt/genieacs/genieacs.env 2>/dev/null | head -n1 | cut -d'=' -f2- || true)
    if [[ -z "$mongo_conn" ]]; then
        # GenieACS 1.2.16 default documented connection; mongodump below
        # verifies that this local unauthenticated endpoint is reachable.
        mongo_conn="mongodb://127.0.0.1/genieacs"
        log_info "URI tidak ditetapkan; memakai koneksi MongoDB default GenieACS 1.2.16 (localhost)."
    fi
    if [[ ! "$mongo_conn" =~ ^mongodb(\+srv)?:// ]]; then
        log_error "Format URI MongoDB tidak valid. Tidak ada perubahan produksi."
    fi
    dump_config="$backup_dir/mongodump.yml"
    TEMP_DUMP_CONFIG="$dump_config"
    MONGO_URI="$mongo_conn" node -e 'process.stdout.write("uri: " + JSON.stringify(process.env.MONGO_URI) + "\n")' > "$dump_config"
    chmod 600 "$dump_config"
    if ! mongodump --config="$dump_config" --archive="$backup_dir/genieacs.archive.gz" --gzip --quiet; then
        rm -f "$dump_config"
        TEMP_DUMP_CONFIG=""
        log_error "Backup MongoDB gagal. Tidak ada file produksi yang diubah."
    fi
    if [[ ! -s "$backup_dir/genieacs.archive.gz" ]]; then
        rm -f "$dump_config"
        log_error "Arsip backup MongoDB kosong. Tidak ada file produksi yang diubah."
    fi
    # Dry-run membaca arsip dan memvalidasi struktur tanpa mengimpor dokumen.
    if ! mongorestore --config="$dump_config" --archive="$backup_dir/genieacs.archive.gz" --gzip --dryRun --quiet; then
        rm -f "$dump_config"
        log_error "Validasi arsip MongoDB gagal. Tidak ada file produksi yang diubah."
    fi
    rm -f "$dump_config"
    TEMP_DUMP_CONFIG=""
    log_success "Backup database MongoDB berhasil dibuat dan lolos validasi dry-run (arsip privat)."
    # Manifest mencatat file yang ada maupun belum ada agar rollback tidak menebak.
    printf 'GENIEACS_DIR=%s\n' "$g_dir" > "$backup_dir/metadata"
    : > "$backup_dir/manifest.tsv"
    backup_item() {
        local key="$1" source="$2" rel="$3"
        if [[ -e "$source" || -L "$source" ]]; then
            mkdir -p "$backup_dir/$(dirname "$rel")"
            cp -a "$source" "$backup_dir/$rel"
            printf 'PRESENT|%s|%s\n' "$key" "$rel" >> "$backup_dir/manifest.tsv"
        else
            printf 'ABSENT|%s|%s\n' "$key" "$rel" >> "$backup_dir/manifest.tsv"
        fi
    }
    # Direktori induk dicatat metadata-nya saja; jangan menyalin seluruh
    # direktori agent karena dapat berisi sesi autentikasi WhatsApp yang besar.
    record_directory_state() {
        local key="$1" path="$2"
        if [[ -d "$path" && ! -L "$path" ]]; then
            stat -c 'PRESENT|%n|%u|%g|%a' "$path" | sed "s#|$path|#|$key|#" >> "$backup_dir/directories.tsv"
        else
            printf 'ABSENT|%s|||\n' "$key" >> "$backup_dir/directories.tsv"
        fi
    }
    : > "$backup_dir/directories.tsv"
    record_directory_state "agent-root" /opt/genieacs-agent
    record_directory_state "ui-dropin-dir" /etc/systemd/system/genieacs-ui.service.d

    for rel in integrated-api.js public/app.js public/app.css public/bot.html public/peta.html public/mywifi.html public/donasi.html public/voice.html bin/genieacs-ui; do
        backup_item "genieacs:$rel" "${g_dir}/$rel" "$rel"
    done
    backup_item "genieacs:bin/genieacs-ui.server-compat.bak" "${g_dir}/bin/genieacs-ui.server-compat.bak" "bin/genieacs-ui.server-compat.bak"
    backup_item "genieacs:bin/genieacs-ui.server-compat.tmp" "${g_dir}/bin/genieacs-ui.server-compat.tmp" "bin/genieacs-ui.server-compat.tmp"
    backup_item "config:genieacs.env" /opt/genieacs/genieacs.env genieacs.env
    backup_item "service:whatsapp" /etc/systemd/system/genieacs-whatsapp.service genieacs-whatsapp.service
    backup_item "dropin:ui-token" /etc/systemd/system/genieacs-ui.service.d/agent-token.conf genieacs-ui.service.d/agent-token.conf
    backup_item "cli:set-bot" /usr/local/bin/set-bot set-bot
    for rel in whatsapp-bot.mjs waLidStore.mjs package.json package-lock.json set-bot.py whatsapp.env node_modules ui-deps; do
        backup_item "agent:$rel" "/opt/genieacs-agent/$rel" "agent/$rel"
    done
    printf 'whatsapp_enabled=%s\nwhatsapp_active=%s\nui_active=%s\n' \
        "$(systemctl is-enabled genieacs-whatsapp.service 2>/dev/null || true)" \
        "$(systemctl is-active genieacs-whatsapp.service 2>/dev/null || true)" \
        "$(systemctl is-active genieacs-ui.service 2>/dev/null || true)" \
        > "$backup_dir/service-state"
    log_success "Backup privat dibuat di: $backup_dir"
    UPGRADE_MUTATION_STARTED=1

    # 3. Salin file router native integrated-api.js
    log_info "Menyalin file router integrated-api.js..."
    cp -f "${FILES_DIR}/integrated-api.js" "${g_dir}/integrated-api.js"
    chmod 644 "${g_dir}/integrated-api.js"

    # 3. Salin file frontend lengkap
    log_info "Menyalin file antarmuka (app.js, app.css, bot.html, peta.html, mywifi.html, donasi.html, voice.html)..."
    mkdir -p "${g_dir}/public"
    cp -f "${FILES_DIR}/public/app.js" "${g_dir}/public/app.js"
    cp -f "${FILES_DIR}/public/app.css" "${g_dir}/public/app.css"
    cp -f "${FILES_DIR}/public/bot.html" "${g_dir}/public/bot.html"
    cp -f "${FILES_DIR}/public/peta.html" "${g_dir}/public/peta.html"
    cp -f "${FILES_DIR}/public/mywifi.html" "${g_dir}/public/mywifi.html"
    cp -f "${FILES_DIR}/public/donasi.html" "${g_dir}/public/donasi.html"
    cp -f "${FILES_DIR}/public/voice.html" "${g_dir}/public/voice.html"
    for rel in app.js app.css bot.html peta.html mywifi.html donasi.html voice.html; do
        chmod 644 "${g_dir}/public/$rel"
        chown genieacs:genieacs "${g_dir}/public/$rel" 2>/dev/null || true
    done

    # 4. Patch bin/genieacs-ui
    log_info "Memodifikasi bin/genieacs-ui untuk mengaktifkan router port 3000..."
    node "${FILES_DIR}/patch-ui.js" "${g_dir}" --apply

    # 5. Dependensi router dipisahkan dari node_modules GenieACS.
    # NODE_PATH pada drop-in UI akan menunjuk ke direktori khusus ini.
    log_info "Menyiapkan dependensi koa-router di direktori terisolasi..."
    local ui_deps="/opt/genieacs-agent/ui-deps"
    mkdir -p "$ui_deps"
    npm install --prefix "$ui_deps" --no-save --no-package-lock --ignore-scripts --no-audit --no-fund koa-router || log_error "Gagal memasang koa-router di direktori terisolasi."
    # npm inherits the installer's private umask (077), which can leave
    # dependency directories unreadable to the genieacs service account.
    chown root:genieacs "$ui_deps"
    chmod 750 "$ui_deps"
    chown -R root:genieacs "$ui_deps/node_modules"
    find "$ui_deps/node_modules" -type d -exec chmod 750 {} +
    find "$ui_deps/node_modules" -type f -exec chmod 640 {} +
    if [[ ! -d "${g_dir}/node_modules/mongodb" ]]; then
        log_error "Driver mongodb tidak ditemukan di instalasi GenieACS; hentikan sebelum mengubah service."
    fi

    # 6. Pasang Worker WhatsApp Bot (Baileys)
    log_info "Menyiapkan worker WhatsApp Bot di /opt/genieacs-agent..."
    mkdir -p /opt/genieacs-agent
    cp -f "${FILES_DIR}/whatsapp/whatsapp-bot.mjs" /opt/genieacs-agent/whatsapp-bot.mjs
    cp -f "${FILES_DIR}/whatsapp/waLidStore.mjs" /opt/genieacs-agent/waLidStore.mjs
    cp -f "${FILES_DIR}/whatsapp/package.json" /opt/genieacs-agent/package.json
    chmod 755 /opt/genieacs-agent/whatsapp-bot.mjs

    log_info "Memasang dependensi WhatsApp Bot (Baileys, Pino, QR)..."
    (cd /opt/genieacs-agent && npm install --omit=dev --no-audit --no-fund) || log_error "Gagal memasang dependensi WhatsApp. Service tidak akan diaktifkan."
    # Preserve private ownership while allowing the unprivileged genieacs
    # service to traverse and read ESM dependencies installed under umask 077.
    chown -R genieacs:genieacs /opt/genieacs-agent/node_modules

    # Buat token internal acak tanpa menampilkan atau memasukkan nilainya ke argumen proses.
    local genieacs_env="/opt/genieacs/genieacs.env"
    if [[ ! -f "$genieacs_env" ]]; then
        log_error "File environment GenieACS tidak ditemukan: $genieacs_env"
    fi
    # Worker WhatsApp tidak memerlukan hak root; pastikan akun layanannya tersedia.
    if ! id genieacs >/dev/null 2>&1; then
        log_error "User sistem genieacs tidak ditemukan. Batalkan pemasangan worker agar tidak berjalan sebagai root."
    fi
    # Simpan token di file khusus, bukan di environment bersama seluruh layanan GenieACS.
    local agent_token agent_env ui_dropin_dir ui_dropin
    agent_env="/opt/genieacs-agent/whatsapp.env"
    agent_token=""
    if [[ -f "$agent_env" ]]; then
        agent_token=$(sed -n 's/^GENIEACS_AGENT_API_TOKEN=//p' "$agent_env" | head -n1)
    fi
    if [[ ! "$agent_token" =~ ^[a-f0-9]{64}$ ]]; then
        agent_token=$(sed -n 's/^GENIEACS_AGENT_API_TOKEN=//p' "$genieacs_env" | head -n1)
    fi
    if [[ ! "$agent_token" =~ ^[a-f0-9]{64}$ ]]; then
        agent_token=$(openssl rand -hex 32)
    fi
    sed -i '/^GENIEACS_AGENT_API_TOKEN=/d' "$genieacs_env"
    printf 'GENIEACS_AGENT_API_TOKEN=%s\nWA_HTTP_PORT=7559\n' "$agent_token" > "$agent_env"
    unset agent_token
    chmod 600 "$genieacs_env" "$agent_env"
    chown genieacs:genieacs "$genieacs_env" "$agent_env"

    # Hanya UI GenieACS dan worker WhatsApp yang membaca token internal.
    ui_dropin_dir="/etc/systemd/system/genieacs-ui.service.d"
    ui_dropin="$ui_dropin_dir/agent-token.conf"
    mkdir -p "$ui_dropin_dir"
    printf '[Service]\nEnvironmentFile=/opt/genieacs-agent/whatsapp.env\nEnvironment=NODE_PATH=/opt/genieacs-agent/ui-deps/node_modules\n' > "$ui_dropin"
    chmod 644 "$ui_dropin"
    chown root:root "$ui_dropin"

    # Jangan ubah permission seluruh pohon auth/session Baileys yang mungkin sudah ada.
    chown genieacs:genieacs /opt/genieacs-agent
    chmod 750 /opt/genieacs-agent
    for rel in whatsapp-bot.mjs waLidStore.mjs package.json package-lock.json set-bot.py; do
        [[ ! -f "/opt/genieacs-agent/$rel" ]] || chown genieacs:genieacs "/opt/genieacs-agent/$rel"
        [[ ! -f "/opt/genieacs-agent/$rel" ]] || chmod 640 "/opt/genieacs-agent/$rel"
    done
    chmod 600 "$agent_env"
    chmod 750 /opt/genieacs-agent/whatsapp-bot.mjs

    # Pasang service systemd WhatsApp
    cp -f "${FILES_DIR}/systemd/genieacs-whatsapp.service" /etc/systemd/system/genieacs-whatsapp.service
    systemctl daemon-reload
    systemctl enable genieacs-whatsapp.service && systemctl restart genieacs-whatsapp.service || log_error "WhatsApp service gagal diaktifkan; periksa journalctl -u genieacs-whatsapp."
    log_success "WhatsApp service berhasil diaktifkan."

    # 7. Pasang CLI Helper set-bot (jika file tersedia)
    if [[ -f "${FILES_DIR}/set-bot.py" ]]; then
        log_info "Memasang tool CLI 'set-bot' di /usr/local/bin/set-bot..."
        cp -f "${FILES_DIR}/set-bot.py" /opt/genieacs-agent/set-bot.py
        chmod +x /opt/genieacs-agent/set-bot.py
        ln -sf /opt/genieacs-agent/set-bot.py /usr/local/bin/set-bot
        log_success "CLI helper 'set-bot' aktif (Ketik 'set-bot' di terminal untuk setting bot)."
    fi

    # 8. Service legacy tidak dihentikan otomatis; verifikasi konflik port secara manual bila diperlukan.

    # 9. Seed Database MongoDB (39 VirtualParameters, Presets, Provisions, ODP)
    log_info "Mengimpor 39 VirtualParameters, Presets, dan struktur ODP..."
    GENIEACS_MONGODB_CONNECTION_URL="${mongo_conn}" node "${FILES_DIR}/seed-mongo.js" "" "${g_dir}" || log_warn "Seeding database tidak selesai; periksa log. Dokumen custom tetap dipertahankan."

    # Update otomatis dari UI dinonaktifkan; repo tidak disalin ke /opt dan git safe.directory tidak diubah.

    # 10. Restart UI service (skip jika dipanggil dari Web UI updater yang menjadwalkan restart asinkron)
    if [[ "${SKIP_UI_RESTART:-0}" != "1" ]]; then
        log_info "Merestart layanan genieacs-ui..."
        systemctl restart genieacs-ui
        sleep 2
    fi

    # 11. Healthcheck Verifikasi
    log_info "Melakukan verifikasi status layanan..."
    local ip
    ip=$(get_server_ip)

    if systemctl is-active genieacs-ui &>/dev/null; then
        log_success "genieacs-ui: ACTIVE"
    else
        log_warn "genieacs-ui status belum aktif, silakan periksa: journalctl -u genieacs-ui -n 20"
    fi

    echo -e "\n${BOLD}${GREEN}================================================================${NC}"
    echo -e "${BOLD}${GREEN}       🎉 INSTALASI / UPGRADE ALL-IN-ONE BERHASIL 100%!        ${NC}"
    echo -e "${BOLD}${GREEN}================================================================${NC}"
    echo -e "Akses seluruh layanan GenieACS All-in-One pada Port Tunggal (3000):"
    echo -e "  • ${BOLD}GenieACS Web UI${NC}     : http://${ip}:3000"
    echo -e "  • ${BOLD}Bot AI & WA Panel${NC}   : http://${ip}:3000/bot"
    echo -e "  • ${BOLD}Peta ODP & Klien${NC}    : http://${ip}:3000/peta"
    echo -e "  • ${BOLD}Portal Mandiri Klien${NC} : http://${ip}:3000/mywifi"
    echo -e "  • ${BOLD}Halaman Donasi${NC}      : http://${ip}:3000/donasi"
    echo -e "  • ${BOLD}Status Bot WhatsApp${NC} : http://${ip}:3000/api/whatsapp/status"
    echo -e "  • ${BOLD}CLI Terminal Helper${NC} : Ketik '${YELLOW}set-bot${NC}' untuk set token Telegram"
    echo -e "${BOLD}${GREEN}================================================================${NC}\n"
}
#  ENTRY POINT
# ==============================================================================
check_root

if [[ "${1:-}" == "--fresh" || "${1:-}" == "-f" ]]; then
    install_fresh_server
elif [[ "${1:-}" == "--upgrade" || "${1:-}" == "-u" ]]; then
    upgrade_existing_server
else
    clear 2>/dev/null || true
    echo -e "${BOLD}${CYAN}================================================================${NC}"
    echo -e "${BOLD}${CYAN}      INSTALLER GENIEACS ALL-IN-ONE (PORT 3000 TERPADU)        ${NC}"
    echo -e "${BOLD}${CYAN}             ALIJAYA NET - AUTO INSTALL & UPGRADE              ${NC}"
    echo -e "${BOLD}${CYAN}================================================================${NC}"
    echo -e "Pilih mode instalasi yang sesuai dengan server Anda:"
    echo -e "  ${BOLD}1)${NC} ${GREEN}Fresh Server${NC}   : Install dari awal (Server Baru/Kosong OS Ubuntu/Debian/Armbian STB)"
    echo -e "  ${BOLD}2)${NC} ${YELLOW}Upgrade Server${NC} : Sudah ada GenieACS standard (Tinggal pasang modul)"
    echo -e "  ${BOLD}3)${NC} Keluar"
    echo -e "${BOLD}${CYAN}================================================================${NC}"
    read -rp "Masukkan pilihan [1-3]: " choice

    case "$choice" in
        1) install_fresh_server ;;
        2) upgrade_existing_server ;;
        3) echo "Dibatalkan."; exit 0 ;;
        *) echo -e "${RED}Pilihan tidak valid!${NC}"; exit 1 ;;
    esac
fi
