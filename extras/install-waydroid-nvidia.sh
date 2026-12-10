#!/usr/bin/env bash
# ============================================================
# Universal Waydroid Setup — Arch Linux (NVIDIA / AMD / Intel)
# ============================================================
set -euo pipefail

# ─── Configuration & Colors ──────────────────────────────────
CONFIG_DIR="$HOME/.config"
LOCAL_BIN="$HOME/.local/bin"
SERVICE_DIR="$CONFIG_DIR/systemd/user"

C_BORDER='\033[38;5;130m'
C_ACCENT='\033[38;5;166m'
C_PRIMARY='\033[38;5;172m'
C_TEXT='\033[38;5;255m'
C_WARNING='\033[38;5;202m'
C_ERROR='\033[38;5;196m'
C_RESET='\033[0m'

say()  { printf '%b %s\n' "${C_ACCENT}==>${C_RESET}" "$*"; }
ok()   { printf '%b %s\n' "${C_PRIMARY}✓${C_RESET}" "$*"; }
warn() { printf '%b %s\n' "${C_WARNING}!${C_RESET}" "$*"; }
die()  { printf '%b %s\n' "${C_ERROR}✗${C_RESET}" "$*" >&2; exit 1; }

# ─── Preflight ───────────────────────────────────────────────
say "Checking system prerequisites..."
[[ -f /etc/arch-release ]] || die "This script is for Arch Linux only."
[[ $EUID -ne 0 ]] || die "Do not run as root. Use your normal user."

AUR=""
for helper in paru yay; do
    command -v "$helper" >/dev/null 2>&1 && { AUR="$helper"; break; }
done
[[ -z "$AUR" ]] && die "No AUR helper (yay/paru) found. Please install one."

if ! sudo -v; then die "sudo access is required."; fi

# ─── Step 1: Detect GPU Hardware ─────────────────────────────
say "Detecting GPU vendor..."
GPU_INFO=$(lspci -nn 2>/dev/null | grep -iE 'vga|3d|display' || true)
GPU_MODE="mesa"

if echo "$GPU_INFO" | grep -qi "nvidia"; then
    GPU_MODE="nvidia"
    ok "NVIDIA GPU detected. Configuring via Venus/Waydroid-NVIDIA."
else
    if echo "$GPU_INFO" | grep -qiE "amd|advanced micro devices"; then
        ok "AMD GPU detected. Using native Mesa acceleration."
    elif echo "$GPU_INFO" | grep -qi "intel"; then
        ok "Intel GPU detected. Using native Mesa acceleration."
    else
        warn "Unknown GPU vendor. Falling back to standard Mesa configuration."
    fi
fi

# ─── Step 2: Install Packages ────────────────────────────────
say "Installing core packages..."
sudo pacman -S --needed --noconfirm lzip jq

if [[ "$GPU_MODE" == "nvidia" ]]; then
    "$AUR" -S --needed --noconfirm waydroid waydroid-nvidia-bin waydroid-script-git
else
    "$AUR" -S --needed --noconfirm waydroid waydroid-script-git
fi
ok "Packages installed."

# ─── Step 3: Initialize Waydroid ─────────────────────────────
say "Initializing Waydroid with GAPPS..."
sudo waydroid init -s GAPPS

if [[ "$GPU_MODE" == "nvidia" ]]; then
    sudo waydroid-nvidia-setup --mode venus
fi

# Instala a camada ARM para tradução
sudo waydroid-extras install libndk
ok "Waydroid initialized."

# ─── Step 4: Network & Display Fixes ─────────────────────────
say "Applying network and display fixes..."
# Fix do bug do NFTables no Arch Linux
sudo sed -i 's/LXC_USE_NFT="true"/LXC_USE_NFT="false"/' /usr/lib/waydroid/data/scripts/waydroid-net.sh

# Desativa o modo multi-janela (evita que os apps abram em janelas soltas no Linux)
waydroid prop set persist.waydroid.multi_windows false

# ─── Step 5: Auto-Detect Resolution ──────────────────────────
say "Detecting primary monitor resolution..."
DETECTED_WIDTH=""
DETECTED_HEIGHT=""

if command -v hyprctl &>/dev/null && command -v jq &>/dev/null; then
    RES_JSON=$(hyprctl monitors -j 2>/dev/null || true)
    if [[ -n "$RES_JSON" ]]; then
        DETECTED_WIDTH=$(echo "$RES_JSON" | jq -r '.[] | select(.focused == true) | .width' 2>/dev/null || true)
        DETECTED_HEIGHT=$(echo "$RES_JSON" | jq -r '.[] | select(.focused == true) | .height' 2>/dev/null || true)
    fi
fi

if [[ -z "$DETECTED_WIDTH" || -z "$DETECTED_HEIGHT" ]]; then
    DETECTED_WIDTH=1920
    DETECTED_HEIGHT=1080
    warn "Could not auto-detect via Hyprland. Using default 1920x1080."
fi

waydroid prop set persist.waydroid.width "$DETECTED_WIDTH"
waydroid prop set persist.waydroid.height "$DETECTED_HEIGHT"
ok "Resolution set to ${DETECTED_WIDTH}x${DETECTED_HEIGHT}."

# ─── Step 6: Keyboard & Session Tweaks ───────────────────────
say "Adjusting keyboard and assistant settings..."
sudo systemctl enable --now waydroid-container.service
waydroid session start &
sleep 5

# Oculta o teclado virtual na tela quando há teclado físico
waydroid adb shell settings put secure show_ime_with_hard_keyboard 0
# Desativa o assistente na tecla Super
sudo lxc-attach -P /var/lib/waydroid/lxc -n waydroid -- pm disable-user --user 0 com.google.android.googlequicksearchbox > /dev/null 2>&1 || true

# ─── Step 7: Shizuku Monitor Setup ───────────────────────────
say "Setting up Shizuku auto-restart..."
mkdir -p "$LOCAL_BIN" "$SERVICE_DIR"

SHIZUKU_LIB=$(sudo waydroid shell -- find /data/app -name "libshizuku.so" 2>/dev/null | tr -d '\r' | head -n 1)

if [[ -z "$SHIZUKU_LIB" ]]; then
    warn "Shizuku not found. Install the APK and open it once. Skipping monitor."
else
    cat > "$LOCAL_BIN/shizuku-monitor.sh" <<EOF
#!/bin/bash
SHIZUKU_BIN="$SHIZUKU_LIB"
while true; do
    if waydroid status 2>/dev/null | grep -qi "RUNNING"; then
        if ! /usr/bin/waydroid shell pidof shizuku_server > /dev/null 2>&1; then
            /usr/bin/waydroid shell \$SHIZUKU_BIN > /dev/null 2>&1
        fi
    fi
    sleep 15
done
EOF
    chmod +x "$LOCAL_BIN/shizuku-monitor.sh"

    echo "$USER ALL=(ALL) NOPASSWD: /usr/bin/waydroid" | sudo tee /etc/sudoers.d/99-waydroid > /dev/null
    sudo chmod 440 /etc/sudoers.d/99-waydroid

    cat > "$SERVICE_DIR/shizuku-monitor.service" <<EOF
[Unit]
Description=Shizuku Auto-Restart Monitor for Waydroid
After=waydroid-container.service

[Service]
Type=simple
ExecStart=$LOCAL_BIN/shizuku-monitor.sh
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
EOF
    systemctl --user daemon-reload
    systemctl --user enable --now shizuku-monitor.service
    ok "Shizuku monitor service enabled."
fi

# ─── Step 8: Hyprland Window Rules ───────────────────────────
say "Applying Hyprland window rules..."
HYPR_CONF="$CONFIG_DIR/hypr/hyprland.conf"
if [[ -f "$HYPR_CONF" ]] && ! grep -q "class:\^(Waydroid)\$" "$HYPR_CONF"; then
    cat >> "$HYPR_CONF" <<EOF

# Waydroid Window Rules
windowrulev2 = float, class:^(Waydroid)\$
windowrulev2 = size ${DETECTED_WIDTH} ${DETECTED_HEIGHT}, class:^(Waydroid)\$
windowrulev2 = center, class:^(Waydroid)\$
EOF
    hyprctl reload > /dev/null 2>&1 || true
    ok "Hyprland window rules added."
fi

echo
printf '%b\n' "${C_PRIMARY}═══════════════════════════════════════════════════════════${C_RESET}"
printf '%b\n' "${C_ACCENT}  Installation Complete! (${GPU_MODE^^} mode)${C_RESET}"
printf '%b\n' "${C_PRIMARY}═══════════════════════════════════════════════════════════${C_RESET}"
echo
printf '%b\n' "  ${C_ACCENT}Launch:${C_RESET} waydroid show-full-ui"
printf '%b\n' "  ${C_ACCENT}Warning:${C_RESET} NEVER use 'sudo chown -R' on ~/.local/share/waydroid/data/"
echo