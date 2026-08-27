#!/usr/bin/env bash
#
# ============================================================================
#  PrivGuard v2.0 — All-in-One Privacy Dashboard for Kali Linux
#  Author: pha9t0m
#
#  DISCLAIMER:
#  This tool was created strictly for EDUCATIONAL AND RESEARCH PURPOSES.
#  It bundles standard, publicly available privacy/security utilities
#  (Tor, UFW, KeePassXC, mat2, Signal) behind one convenient menu.
#  The author assumes no responsibility for misuse. Use responsibly and
#  in compliance with the laws of your country.
# ============================================================================
#
# USAGE:
#   chmod +x privguard.sh
#   ./privguard.sh
#
# This script is self-contained: a single file, no external dependencies
# beyond standard apt packages, which it installs automatically as needed.
#
set -uo pipefail

# ----------------------------------------------------------------------------
# CONFIG
# ----------------------------------------------------------------------------
NAME="${PRIVGUARD_NAME:-pha9t0m}"
VERSION="2.0"
BACKUP_DIR="/var/lib/privguard"
RESOLV_BACKUP="$BACKUP_DIR/resolv.conf.bak"
STATE_FILE="$BACKUP_DIR/state"
IFACE_FILE="$BACKUP_DIR/iface"
NO_INSTALL_MARK="$BACKUP_DIR/.no_global_install"
LOG_FILE="/var/log/privguard.log"
CONNECTIVITY_TIMEOUT=8
GLOBAL_PATH="/usr/local/bin/privguard"
VAULT_FILE="$HOME/.privguard_vault.img"
VAULT_MOUNT="/mnt/privguard_vault"
VAULT_MAPPER="privguard_vault"
VAULT_LOOP_FILE="$BACKUP_DIR/vault_loop"

# ----------------------------------------------------------------------------
# COLORS  (warnings / risks / disclaimers = RED, as requested)
# ----------------------------------------------------------------------------
GREEN='\033[0;32m'
RED='\033[1;31m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

info()    { echo -e "${GREEN}[+]${NC} $1"; }
warn()    { echo -e "${RED}[!]${NC} $1"; }
err()     { echo -e "${RED}[-]${NC} $1"; }
success() { echo -e "${GREEN}${BOLD}[OK]${NC} $1"; }
risk()    { echo -e "${RED}${BOLD}RISK:${NC} ${RED}$1${NC}"; }

pause() {
    echo ""
    read -rp "Press Enter to return to the menu..." _
}

confirm() {
    local prompt="$1"
    read -rp "$prompt [y/N]: " ans
    [[ "$ans" =~ ^[Yy]$ ]]
}

log() {
    local ts
    ts="$(date '+%Y-%m-%d %H:%M:%S')"
    echo "[$ts] $1" | sudo tee -a "$LOG_FILE" >/dev/null 2>&1 || true
}

# ----------------------------------------------------------------------------
# PREREQUISITES
# ----------------------------------------------------------------------------
ensure_tools() {
    local need_install=()
    command -v figlet   &>/dev/null || need_install+=(figlet)
    command -v lolcat   &>/dev/null || need_install+=(lolcat)
    if [[ ${#need_install[@]} -gt 0 ]]; then
        echo "Installing first-run dependencies: ${need_install[*]}..."
        sudo apt-get update -qq
        sudo apt-get install -y "${need_install[@]}"
    fi
    sudo mkdir -p "$BACKUP_DIR" 2>/dev/null || true
    sudo touch "$LOG_FILE" 2>/dev/null || true
    log "PrivGuard started by $(whoami)."
}

USE_WHIPTAIL=0

# ----------------------------------------------------------------------------
# BANNER / DISCLAIMER
# ----------------------------------------------------------------------------
banner() {
    clear
    if command -v figlet &>/dev/null && command -v lolcat &>/dev/null; then
        figlet -f slant "$NAME" | lolcat
    else
        echo "==== $NAME ===="
    fi
    echo -e "${CYAN}PrivGuard v${VERSION} — All-in-One Privacy Dashboard${NC}"
    echo -e "${RED}Built by ${NAME} for educational and research purposes only.${NC}"
    echo -e "${RED}The author is not responsible for any misuse of this tool.${NC}"
    echo ""
}

# ----------------------------------------------------------------------------
# NETWORK INTERFACE AUTO-DETECTION
# ----------------------------------------------------------------------------
detect_iface() {
    local iface
    iface="$(ip route show default 2>/dev/null | awk '/default/ {print $5; exit}')"
    if [[ -z "$iface" ]]; then
        iface="$(nmcli -t -f DEVICE,STATE device status 2>/dev/null | awk -F: '$2=="connected" {print $1; exit}')"
    fi
    echo "${iface:-wlan0}"
}

load_iface() {
    if [[ -f "$IFACE_FILE" ]]; then
        cat "$IFACE_FILE"
    else
        detect_iface
    fi
}

IFACE="${PRIVGUARD_IFACE:-$(load_iface)}"

action_change_iface() {
    local detected
    detected="$(detect_iface)"
    echo "Currently configured interface: $IFACE"
    echo "Auto-detected active interface: $detected"
    echo ""
    read -rp "Enter interface name to use [leave empty to keep '$IFACE']: " newif
    if [[ -n "$newif" ]]; then
        IFACE="$newif"
        echo "$IFACE" | sudo tee "$IFACE_FILE" >/dev/null
        success "Interface set to $IFACE."
        log "Interface manually set to $IFACE."
    else
        info "Kept current interface: $IFACE"
    fi
}

# ----------------------------------------------------------------------------
# STATUS MARKERS (✓ / ✗ used in the menu)
# ----------------------------------------------------------------------------
mark() {
    command -v "$1" &>/dev/null && echo "✓" || echo "✗"
}

ufw_mark() {
    sudo ufw status 2>/dev/null | grep -q "Status: active" && echo "✓" || echo "✗"
}

privacy_mark() {
    if [[ -f "$STATE_FILE" ]] && [[ "$(cat "$STATE_FILE" 2>/dev/null)" == "on" ]]; then
        echo "ON"
    else
        echo "OFF"
    fi
}

# ----------------------------------------------------------------------------
# CONNECTIVITY CHECK
# ----------------------------------------------------------------------------
check_internet() {
    timeout "$CONNECTIVITY_TIMEOUT" ping -c 2 -W 3 1.1.1.1 &>/dev/null || return 1
    timeout "$CONNECTIVITY_TIMEOUT" ping -c 2 -W 3 google.com &>/dev/null || return 1
    return 0
}

# ----------------------------------------------------------------------------
# CORE: ANONSURF / TOR ROUTING
# ----------------------------------------------------------------------------
install_anonsurf() {
    if command -v anonsurf &>/dev/null; then
        info "Anonsurf is already installed."
        return 0
    fi
    info "Installing Anonsurf (routes all system traffic through Tor)..."
    log "Installing anonsurf."
    sudo apt-get update -qq
    sudo apt-get install -y git tor
    local tmpdir
    tmpdir="$(mktemp -d)"
    if git clone https://github.com/Und3rf10w/kali-anonsurf.git "$tmpdir/kali-anonsurf"; then
        (cd "$tmpdir/kali-anonsurf" && sudo chmod +x installer.sh && sudo ./installer.sh)
    else
        err "Could not clone Anonsurf repository. Check your internet connection."
        log "ERROR: anonsurf clone failed."
    fi
    rm -rf "$tmpdir"
}

action_priv_on() {
    install_anonsurf
    sudo mkdir -p "$BACKUP_DIR" 2>/dev/null || true
    sudo cp -f /etc/resolv.conf "$RESOLV_BACKUP" 2>/dev/null || true

    info "Starting Anonsurf..."
    sudo anonsurf start 2>/dev/null || warn "Anonsurf failed to start."

    info "Randomizing MAC address on $IFACE..."
    if command -v macchanger &>/dev/null && ip link show "$IFACE" &>/dev/null; then
        sudo nmcli radio wifi off 2>/dev/null
        sudo ip link set "$IFACE" down 2>/dev/null
        sudo macchanger -r "$IFACE" 2>/dev/null || warn "MAC randomization failed."
        sudo ip link set "$IFACE" up 2>/dev/null
        sudo nmcli radio wifi on 2>/dev/null
        sleep 3
    else
        warn "Interface $IFACE not found. Use the 'Change Interface' menu option."
    fi

    info "Disabling swap..."
    sudo swapoff -a 2>/dev/null || true

    info "Disabling hibernation..."
    sudo systemctl mask hibernate.target hybrid-sleep.target 2>/dev/null || true

    echo "on" | sudo tee "$STATE_FILE" >/dev/null
    log "Privacy mode ENABLED."

    info "Testing connectivity..."
    sleep 3
    if check_internet; then
        success "Privacy mode is active and internet is working."
        sudo anonsurf myip 2>/dev/null || true
    else
        err "Internet broke! Automatically rolling back..."
        log "Privacy mode broke connectivity, auto-rollback triggered."
        action_priv_off
        warn "Reverted to normal mode because privacy mode broke connectivity."
    fi
}

action_priv_off() {
    info "Stopping Anonsurf..."
    sudo anonsurf stop 2>/dev/null || true
    sudo systemctl stop tor 2>/dev/null || true

    info "Restoring original MAC address..."
    if command -v macchanger &>/dev/null && ip link show "$IFACE" &>/dev/null; then
        sudo ip link set "$IFACE" down 2>/dev/null
        sudo macchanger -p "$IFACE" 2>/dev/null || true
        sudo ip link set "$IFACE" up 2>/dev/null
    fi

    info "Restoring resolv.conf..."
    if [[ -f "$RESOLV_BACKUP" ]]; then
        sudo cp -f "$RESOLV_BACKUP" /etc/resolv.conf 2>/dev/null || true
    fi

    info "Re-enabling swap..."
    sudo swapon -a 2>/dev/null || true

    info "Re-enabling hibernation..."
    sudo systemctl unmask hibernate.target hybrid-sleep.target 2>/dev/null || true

    info "Restarting NetworkManager..."
    sudo systemctl restart NetworkManager
    sleep 3

    echo "off" | sudo tee "$STATE_FILE" >/dev/null
    log "Privacy mode DISABLED."

    if check_internet; then
        success "Back to normal mode. Internet is working."
    else
        warn "Internet still broken. Use 'Emergency Network Fix' or 'FULL RESET'."
    fi
}

action_priv_status() {
    echo "--- Current Status ---"
    command -v anonsurf &>/dev/null && sudo anonsurf status || echo "Anonsurf is not installed."
    echo ""
    echo "Interface: $IFACE"
    echo "Swap: $(swapon --show 2>/dev/null || echo 'disabled')"
    echo "Privacy mode: $(privacy_mark)"
    echo ""
    if check_internet; then
        success "Internet is connected and working."
    else
        warn "Internet is currently down or unreachable."
    fi
}

# ----------------------------------------------------------------------------
# EMERGENCY NETWORK FIX
# ----------------------------------------------------------------------------
action_netfix() {
    risk "Use this ONLY if your internet is broken. It force-resets firewall"
    risk "rules, DNS, and IPv6 back to safe defaults."
    echo ""
    warn "Running emergency network reset..."
    log "Emergency network reset triggered."
    sudo anonsurf stop 2>/dev/null || true
    sudo systemctl stop tor 2>/dev/null || true
    sudo iptables -F; sudo iptables -X; sudo iptables -t nat -F; sudo iptables -t nat -X
    sudo iptables -P INPUT ACCEPT; sudo iptables -P OUTPUT ACCEPT; sudo iptables -P FORWARD ACCEPT
    sudo ip6tables -F 2>/dev/null || true
    sudo sysctl -w net.ipv6.conf.all.disable_ipv6=0 >/dev/null
    sudo sysctl -w net.ipv6.conf.default.disable_ipv6=0 >/dev/null
    sudo rm -f /etc/resolv.conf
    if [[ -f "$RESOLV_BACKUP" ]]; then
        sudo cp "$RESOLV_BACKUP" /etc/resolv.conf
    else
        printf "nameserver 8.8.8.8\nnameserver 1.1.1.1\n" | sudo tee /etc/resolv.conf >/dev/null
    fi
    sudo systemctl restart NetworkManager
    sleep 3
    if check_internet; then
        success "Emergency fix worked. Internet is back."
    else
        err "Still broken. Try: sudo reboot"
    fi
}

# ----------------------------------------------------------------------------
# TOOL INSTALLERS
# ----------------------------------------------------------------------------
action_torbrowser() {
    info "Installing Tor Browser..."
    sudo apt-get install -y torbrowser-launcher
    log "Installed Tor Browser."
    success "Installed. Run with: torbrowser-launcher"
}

action_keepassxc() {
    info "Installing KeePassXC..."
    sudo apt-get install -y keepassxc
    log "Installed KeePassXC."
    success "Installed."
}

action_ufw() {
    info "Installing and enabling UFW firewall..."
    sudo apt-get install -y ufw
    sudo ufw default deny incoming
    sudo ufw default allow outgoing
    sudo ufw --force enable
    sudo ufw status verbose
    log "UFW firewall enabled."
}

action_mat2() {
    info "Installing mat2..."
    sudo apt-get install -y mat2
    log "Installed mat2."
    success "Installed. Usage: mat2 --inplace yourfile.jpg"
}

action_signal() {
    if command -v signal-desktop &>/dev/null; then
        info "Signal is already installed."
        return
    fi
    info "Installing Signal Desktop..."
    wget -qO- https://updates.signal.org/desktop/apt/keys.asc | sudo tee /usr/share/keyrings/signal-desktop-keyring.gpg > /dev/null
    echo 'deb [arch=amd64 signed-by=/usr/share/keyrings/signal-desktop-keyring.gpg] https://updates.signal.org/desktop/apt xenial main' | \
        sudo tee /etc/apt/sources.list.d/signal-xenial.list >/dev/null
    sudo apt-get update -qq
    sudo apt-get install -y signal-desktop
    log "Installed Signal."
    success "Installed."
}

# ----------------------------------------------------------------------------
# COMBINED ACTIONS
# ----------------------------------------------------------------------------
action_do_everything() {
    log "DO EVERYTHING triggered."
    action_torbrowser
    action_keepassxc
    action_mat2
    action_signal
    action_ufw
    action_priv_on
    success "Everything has been installed and enabled."
}

action_full_reset() {
    warn "Performing full reset..."
    log "FULL RESET triggered."
    action_priv_off
    sudo ufw --force disable 2>/dev/null || true
    info "Firewall disabled."
    success "Full reset complete. System is back to its normal, default state."
}

# ----------------------------------------------------------------------------
# LIMITATIONS / HONEST DISCLOSURE
# ----------------------------------------------------------------------------
show_limitations() {
    echo -e "${BOLD}What PrivGuard DOES cover:${NC}"
    echo "  - Network traffic is routed through Tor (your real IP is hidden)"
    echo "  - MAC address is randomized (harder to track on Wi-Fi networks)"
    echo "  - Swap and hibernation are disabled (less chance of RAM data leaking to disk)"
    echo "  - A reliable on/off/reset system with automatic rollback"
    echo ""
    echo -e "${RED}${BOLD}What PrivGuard does NOT cover:${NC}"
    echo ""
    echo -e "${RED}1. Unencrypted disk (the biggest gap)${NC}"
    echo "   None of this matters if your laptop is lost or stolen and someone"
    echo "   pulls the drive — files are unencrypted at rest. Full-disk"
    echo "   encryption (LUKS/Encrypted LVM) must be enabled at install time;"
    echo "   it cannot easily be added after the fact."
    echo ""
    echo -e "${RED}2. Browser fingerprinting${NC}"
    echo "   Even with system-wide Tor, browsing with a regular browser (not"
    echo "   the real Tor Browser) can still fingerprint you via fonts, screen"
    echo "   resolution, extensions, etc. — even without your real IP."
    echo ""
    echo -e "${RED}3. Logged-in accounts${NC}"
    echo "   If you're signed into Gmail, Google, or any identified account,"
    echo "   no hidden IP helps — the site already knows who you are."
    echo ""
    echo -e "${RED}4. File metadata${NC}"
    echo "   Photos and files usually carry metadata (GPS, device model)"
    echo "   unless explicitly stripped (see the mat2 option)."
    echo ""
    echo -e "${BOLD}Honest summary:${NC}"
    echo "  For everyday privacy against casual network tracking, ads, and your"
    echo "  ISP — this setup is genuinely solid."
    echo "  For complete anonymity against a serious, well-resourced adversary —"
    echo "  no combination of tools alone is enough. That level requires Tails OS,"
    echo "  strict operational discipline, and full separation of identities."
}

# ----------------------------------------------------------------------------
# ENCRYPTED VAULT (LUKS container file — no repartitioning needed)
# ----------------------------------------------------------------------------
vault_mark() {
    [[ -f "$VAULT_FILE" ]] && echo "✓ exists" || echo "✗ none"
}

action_vault_create() {
    if [[ -f "$VAULT_FILE" ]]; then
        warn "A vault already exists at $VAULT_FILE. Use 'Open Vault' instead."
        return
    fi
    sudo apt-get install -y cryptsetup >/dev/null
    read -rp "Vault size in MB (e.g. 500): " size_mb
    if ! [[ "$size_mb" =~ ^[0-9]+$ ]]; then
        err "Invalid size."
        return
    fi
    info "Allocating ${size_mb}MB vault file (this can take a moment)..."
    dd if=/dev/zero of="$VAULT_FILE" bs=1M count="$size_mb" status=progress
    info "Setting up LUKS encryption — you'll be asked to set a passphrase now."
    sudo cryptsetup luksFormat "$VAULT_FILE"
    info "Opening the new vault..."
    sudo cryptsetup luksOpen "$VAULT_FILE" "$VAULT_MAPPER"
    sudo mkfs.ext4 -q "/dev/mapper/$VAULT_MAPPER"
    sudo mkdir -p "$VAULT_MOUNT"
    sudo mount "/dev/mapper/$VAULT_MAPPER" "$VAULT_MOUNT"
    sudo chown "$(id -u):$(id -g)" "$VAULT_MOUNT"
    log "Encrypted vault created at $VAULT_FILE."
    success "Vault created and mounted at $VAULT_MOUNT. Put sensitive files there."
    warn "Remember to close it when done (menu option: Close Vault)."
}

action_vault_open() {
    if [[ ! -f "$VAULT_FILE" ]]; then
        warn "No vault found. Create one first."
        return
    fi
    if mountpoint -q "$VAULT_MOUNT" 2>/dev/null; then
        info "Vault is already open at $VAULT_MOUNT."
        return
    fi
    info "Opening vault — enter your passphrase when prompted."
    sudo cryptsetup luksOpen "$VAULT_FILE" "$VAULT_MAPPER"
    sudo mkdir -p "$VAULT_MOUNT"
    sudo mount "/dev/mapper/$VAULT_MAPPER" "$VAULT_MOUNT"
    log "Vault opened."
    success "Vault mounted at $VAULT_MOUNT."
}

action_vault_close() {
    if ! mountpoint -q "$VAULT_MOUNT" 2>/dev/null; then
        info "Vault is not currently open."
        return
    fi
    sudo umount "$VAULT_MOUNT"
    sudo cryptsetup luksClose "$VAULT_MAPPER"
    log "Vault closed."
    success "Vault closed and locked."
}

# ----------------------------------------------------------------------------
# LEAK TEST (IP / DNS / Tor status)
# ----------------------------------------------------------------------------
action_leak_test() {
    echo -e "${CYAN}--- Leak Test ---${NC}"
    echo ""
    info "Public IP address:"
    curl -s --max-time 8 https://ifconfig.me || echo "(could not reach ifconfig.me)"
    echo ""
    echo ""
    info "Tor exit-node check:"
    curl -s --max-time 8 https://check.torproject.org/api/ip || echo "(could not reach check.torproject.org)"
    echo ""
    echo ""
    info "Current DNS servers in use:"
    cat /etc/resolv.conf 2>/dev/null | grep nameserver || echo "(none found)"
    echo ""
    warn "This checks IP/DNS only. Browser WebRTC leaks must be tested inside"
    warn "the browser itself — open this page manually: https://browserleaks.com/webrtc"
}

# ----------------------------------------------------------------------------
# PANIC BUTTON
# ----------------------------------------------------------------------------
action_panic() {
    log "PANIC button triggered."
    warn "PANIC MODE ACTIVE — locking down..."

    pkill -9 -f firefox 2>/dev/null || true
    pkill -9 -f tor-browser 2>/dev/null || true
    pkill -9 -f signal-desktop 2>/dev/null || true

    command -v xclip &>/dev/null && (echo -n | xclip -selection clipboard 2>/dev/null || true)

    sudo nmcli networking off 2>/dev/null || sudo systemctl stop NetworkManager 2>/dev/null || true

    loginctl lock-session 2>/dev/null || \
        gnome-screensaver-command -l 2>/dev/null || \
        xdg-screensaver lock 2>/dev/null || \
        warn "Could not auto-lock screen. Lock it manually now (Super+L)."

    success "Panic actions completed: network disconnected, sensitive apps closed, screen locked."
}

# ----------------------------------------------------------------------------
# IDENTITY SEPARATION (extra users with encrypted home directories)
# ----------------------------------------------------------------------------
action_create_identity() {
    read -rp "Username for the new identity (lowercase, no spaces): " newuser
    if [[ -z "$newuser" ]] || [[ "$newuser" =~ [[:space:]] ]]; then
        err "Invalid username."
        return
    fi
    if id "$newuser" &>/dev/null; then
        warn "User '$newuser' already exists."
        return
    fi
    sudo apt-get install -y ecryptfs-utils >/dev/null
    sudo adduser --encrypt-home "$newuser"
    log "Created identity user: $newuser"
    success "Identity '$newuser' created with an encrypted home directory."
    info "Switch to it with: su - $newuser   (or select it at the login screen)"
    warn "Never log into your real accounts (Gmail, etc.) while using this identity"
    warn "if the goal is to keep it separate from your real identity."
}

# ----------------------------------------------------------------------------
# LICENSE & SECURITY RULES
# ----------------------------------------------------------------------------
action_license() {
    echo -e "${CYAN}${BOLD}PrivGuard — Terms of Use & Security Rules${NC}"
    echo ""
    echo -e "${BOLD}1. Purpose${NC}"
    echo "   This tool is provided strictly for educational and research purposes,"
    echo "   to help you understand and apply personal privacy practices on your"
    echo "   own systems."
    echo ""
    echo -e "${BOLD}2. No Warranty${NC}"
    echo "   This software is provided \"as is\", without warranty of any kind."
    echo "   The author is not liable for data loss, system issues, or any"
    echo "   consequences resulting from its use."
    echo ""
    echo -e "${BOLD}3. Your Responsibility${NC}"
    echo "   You are solely responsible for complying with the laws of your"
    echo "   country regarding privacy tools, encryption, and anonymization"
    echo "   software. Some jurisdictions restrict or regulate these tools."
    echo ""
    echo -e "${BOLD}4. Consent & Ownership${NC}"
    echo "   Only run this script on devices you own or have explicit permission"
    echo "   to modify. Running it on systems you do not control may violate"
    echo "   computer-misuse laws."
    echo ""
    echo -e "${RED}${BOLD}5. Security Rules${NC}"
    echo -e "${RED}   - Never share your Vault passphrase or Identity passwords.${NC}"
    echo -e "${RED}   - Always use 'Close Vault' when done, to keep it locked.${NC}"
    echo -e "${RED}   - Keep independent backups before FULL RESET or PANIC BUTTON.${NC}"
    echo -e "${RED}   - This tool does NOT replace full-disk encryption, safe${NC}"
    echo -e "${RED}     browsing habits, or general operational-security discipline.${NC}"
    echo ""
    echo -e "${RED}${BOLD}6. No Malicious Use${NC}"
    echo -e "${RED}   This tool must not be used to conceal illegal activity, evade${NC}"
    echo -e "${RED}   lawful investigation, or harm others. It is a personal privacy${NC}"
    echo -e "${RED}   toolkit — not an anti-forensics tool for wrongdoing.${NC}"
}

# ----------------------------------------------------------------------------
# GLOBAL SELF-INSTALL (offered once)
# ----------------------------------------------------------------------------
maybe_self_install() {
    local self_path
    self_path="$(readlink -f "$0")"
    [[ "$self_path" == "$GLOBAL_PATH" ]] && return
    [[ -f "$NO_INSTALL_MARK" ]] && return

    echo ""
    if confirm "Install PrivGuard globally so you can just type 'privguard' next time?"; then
        sudo cp "$self_path" "$GLOBAL_PATH"
        sudo chmod +x "$GLOBAL_PATH"
        success "Done! From now on, just run: privguard"
        log "Installed globally to $GLOBAL_PATH."
    else
        sudo touch "$NO_INSTALL_MARK" 2>/dev/null || true
        info "Okay, not installing globally. Run this script with ./privguard.sh next time."
    fi
    sleep 1
}

# ----------------------------------------------------------------------------
# MENU — whiptail version (falls back to plain text if unavailable)
# ----------------------------------------------------------------------------
show_menu_whiptail() {
    local menu_choice
    menu_choice=$(whiptail --title "PrivGuard v${VERSION} — by ${NAME}" \
        --menu "Interface: ${IFACE}   |   Privacy Mode: $(privacy_mark)\nUse arrow keys, Enter to select, Esc to exit." \
        30 80 20 \
        "1"  "Enable Privacy Mode          [$(privacy_mark)]" \
        "2"  "Disable Privacy Mode" \
        "3"  "Show Status" \
        "4"  "Emergency Network Fix" \
        "5"  "Install Tor Browser          [$(mark torbrowser-launcher)]" \
        "6"  "Install KeePassXC            [$(mark keepassxc)]" \
        "7"  "Install & Enable Firewall    [$(ufw_mark)]" \
        "8"  "Install mat2                 [$(mark mat2)]" \
        "9"  "Install Signal               [$(mark signal-desktop)]" \
        "10" "DO EVERYTHING" \
        "11" "What does this NOT protect against?" \
        "12" "FULL RESET" \
        "13" "Change Network Interface (current: ${IFACE})" \
        "14" "Create Encrypted Vault       [$(vault_mark)]" \
        "15" "Open Vault" \
        "16" "Close Vault" \
        "17" "Leak Test (IP / DNS / Tor)" \
        "18" "PANIC BUTTON (emergency lockdown)" \
        "19" "Create Separate Identity (encrypted user)" \
        "20" "License & Security Rules" \
        "0"  "Exit" \
        3>&1 1>&2 2>&3)
    local exit_status=$?
    clear
    if [[ $exit_status -ne 0 ]]; then
        echo "Goodbye."
        log "PrivGuard exited."
        exit 0
    fi
    dispatch "$menu_choice"
}

show_menu_plain() {
    banner
    echo -e "${CYAN}=========================== MAIN MENU ===========================${NC}"
    echo "  1) Enable Privacy Mode        [$(privacy_mark)]"
    echo "  2) Disable Privacy Mode"
    echo "  3) Show Status"
    echo "  4) Emergency Network Fix"
    echo "  5) Install Tor Browser        [$(mark torbrowser-launcher)]"
    echo "  6) Install KeePassXC          [$(mark keepassxc)]"
    echo "  7) Install & Enable Firewall  [$(ufw_mark)]"
    echo "  8) Install mat2               [$(mark mat2)]"
    echo "  9) Install Signal             [$(mark signal-desktop)]"
    echo " 10) DO EVERYTHING"
    echo " 11) What does this NOT protect against?"
    echo " 12) FULL RESET"
    echo " 13) Change Network Interface (current: $IFACE)"
    echo " 14) Create Encrypted Vault     [$(vault_mark)]"
    echo " 15) Open Vault"
    echo " 16) Close Vault"
    echo " 17) Leak Test (IP / DNS / Tor)"
    echo " 18) PANIC BUTTON (emergency lockdown)"
    echo " 19) Create Separate Identity (encrypted user)"
    echo " 20) License & Security Rules"
    echo "  0) Exit"
    echo -e "${CYAN}===================================================================${NC}"
    echo ""
    read -rp "Enter your choice: " choice
    echo ""
    dispatch "$choice"
}

# ----------------------------------------------------------------------------
# PER-OPTION DESCRIPTIONS  (shown BEFORE asking for confirmation)
# ----------------------------------------------------------------------------
desc_1() {
    echo -e "${BOLD}Enable Privacy Mode${NC}"
    echo "What it does:"
    echo "  - Routes all system traffic through Tor"
    echo "  - Randomizes your MAC address"
    echo "  - Disables swap and hibernation"
    echo "What it does NOT do:"
    echo "  - Does not encrypt your disk"
    echo "  - Does not anonymize your browser fingerprint"
    echo "  - Does not hide you from sites you're logged into"
    echo ""
    risk "Browsing will be slower; some sites block Tor exit nodes."
    risk "Auto-rollback runs if your internet breaks."
}
desc_2() {
    echo -e "${BOLD}Disable Privacy Mode${NC}"
    echo "What it does:"
    echo "  - Reverts everything from Enable Privacy Mode back to normal"
    echo "What it does NOT do:"
    echo "  - Does not uninstall any tools"
    echo "  - Does not delete your Vault or Identities"
    echo ""
    echo "No risk — safe to run anytime."
}
desc_3() {
    echo -e "${BOLD}Show Status${NC}"
    echo "What it does:"
    echo "  - Displays current Anonsurf, swap, and internet status (read-only)"
    echo "What it does NOT do:"
    echo "  - Makes no changes to your system"
    echo ""
    echo "No risk."
}
desc_4() {
    echo -e "${BOLD}Emergency Network Fix${NC}"
    echo "What it does:"
    echo "  - Force-flushes iptables rules"
    echo "  - Resets DNS to safe defaults"
    echo "  - Restarts NetworkManager"
    echo "What it does NOT do:"
    echo "  - Cannot fix hardware issues, ISP outages, or Wi-Fi driver bugs"
    echo ""
    echo "Use ONLY if your internet is currently broken."
}
desc_5() {
    echo -e "${BOLD}Install Tor Browser${NC}"
    echo "What it does:"
    echo "  - Installs the official Tor Browser package"
    echo "What it does NOT do:"
    echo "  - Does not launch or configure it for you — you must open and use"
    echo "    it yourself for real browser-level anonymity"
    echo ""
    echo "No major risk — standard official software."
}
desc_6() {
    echo -e "${BOLD}Install KeePassXC${NC}"
    echo "What it does:"
    echo "  - Installs a local, offline password manager"
    echo "What it does NOT do:"
    echo "  - Does not sync passwords online"
    echo "  - Does not protect against keyloggers already on your system"
    echo ""
    echo "No risk."
}
desc_7() {
    echo -e "${BOLD}Install & Enable Firewall (UFW)${NC}"
    echo "What it does:"
    echo "  - Blocks unsolicited incoming connections by default"
    echo "What it does NOT do:"
    echo "  - Does not stop outgoing data leaks"
    echo "  - Is not a replacement for antivirus/anti-malware"
    echo ""
    risk "May block SSH, file sharing, or remote-access tools you rely on"
    risk "unless you explicitly allow those ports afterward."
}
desc_8() {
    echo -e "${BOLD}Install mat2 (metadata remover)${NC}"
    echo "What it does:"
    echo "  - Installs a tool to strip metadata (GPS, device info) from files"
    echo "What it does NOT do:"
    echo "  - Does not run automatically — you must run it on each file manually"
    echo ""
    echo "No risk."
}
desc_9() {
    echo -e "${BOLD}Install Signal${NC}"
    echo "What it does:"
    echo "  - Installs Signal, an end-to-end encrypted messenger"
    echo "What it does NOT do:"
    echo "  - Does not protect you if the person you message isn't careful too"
    echo "  - Minimal metadata is still generated (who/when, not content)"
    echo ""
    echo "No risk."
}
desc_10() {
    echo -e "${BOLD}DO EVERYTHING${NC}"
    echo "What it does:"
    echo "  - Installs every tool above AND enables Privacy Mode in one go"
    echo "What it does NOT do:"
    echo "  - Does not create a Vault or a separate Identity (do those separately)"
    echo ""
    risk "Combines every risk listed above. Takes several minutes and may ask"
    risk "for your sudo password multiple times."
}
desc_12() {
    echo -e "${BOLD}FULL RESET${NC}"
    echo "What it does:"
    echo "  - Reverts Privacy Mode and disables the firewall"
    echo "What it does NOT do:"
    echo "  - Does NOT uninstall apps, and does NOT delete your Vault or Identities"
    echo ""
    risk "You will lose Tor anonymization and firewall protection immediately."
}
desc_13() {
    echo -e "${BOLD}Change Network Interface${NC}"
    echo "What it does:"
    echo "  - Changes which network interface MAC-randomization targets"
    echo "What it does NOT do:"
    echo "  - Makes no other system changes"
    echo ""
    echo "No risk."
}
desc_14() {
    echo -e "${BOLD}Create Encrypted Vault${NC}"
    echo "What it does:"
    echo "  - Creates a LUKS-encrypted file container of a size you choose"
    echo "What it does NOT do:"
    echo "  - Does NOT encrypt the rest of your disk — only this container"
    echo ""
    risk "If you forget the passphrase, the data is UNRECOVERABLE by design."
}
desc_15() {
    echo -e "${BOLD}Open Vault${NC}"
    echo "What it does:"
    echo "  - Mounts your existing encrypted Vault after you enter its passphrase"
    echo "What it does NOT do:"
    echo "  - Nothing else changes on your system"
    echo ""
    echo "No risk beyond needing the correct passphrase."
}
desc_16() {
    echo -e "${BOLD}Close Vault${NC}"
    echo "What it does:"
    echo "  - Unmounts and re-locks the Vault"
    echo "What it does NOT do:"
    echo "  - Does not delete any files inside it"
    echo ""
    echo "No risk — recommended after every use."
}
desc_17() {
    echo -e "${BOLD}Leak Test${NC}"
    echo "What it does:"
    echo "  - Checks your public IP, Tor status, and current DNS servers (read-only)"
    echo "What it does NOT do:"
    echo "  - Does NOT test WebRTC leaks — that must be checked inside a browser"
    echo ""
    echo "No risk."
}
desc_18() {
    echo -e "${BOLD}PANIC BUTTON${NC}"
    echo "What it does:"
    echo "  - Force-closes browsers and Signal"
    echo "  - Disconnects ALL networking"
    echo "  - Clears the clipboard and locks your screen"
    echo "What it does NOT do:"
    echo "  - Does NOT delete or hide files already on disk (use the Vault for that)"
    echo ""
    risk "You must manually restore networking afterward (Emergency Network Fix"
    risk "or FULL RESET). Use only in a real emergency."
}
desc_19() {
    echo -e "${BOLD}Create Separate Identity${NC}"
    echo "What it does:"
    echo "  - Creates a new Linux user account with its own encrypted home folder"
    echo "What it does NOT do:"
    echo "  - Does NOT automatically anonymize that user's traffic (enable"
    echo "    Privacy Mode separately while using it)"
    echo "  - Does NOT protect you if you log into your real accounts from it"
    echo ""
    risk "Requires setting both a login password and an encryption passphrase."
}

# ----------------------------------------------------------------------------
# ACTION MAP + DISPATCH  (shows description, then asks for confirmation)
# ----------------------------------------------------------------------------
declare -A ACTIONS=(
    [1]=action_priv_on        [2]=action_priv_off       [3]=action_priv_status
    [4]=action_netfix         [5]=action_torbrowser     [6]=action_keepassxc
    [7]=action_ufw            [8]=action_mat2           [9]=action_signal
    [10]=action_do_everything [12]=action_full_reset    [13]=action_change_iface
    [14]=action_vault_create  [15]=action_vault_open    [16]=action_vault_close
    [17]=action_leak_test     [18]=action_panic         [19]=action_create_identity
)

dispatch() {
    local choice="$1"

    case "$choice" in
        0)
            echo "Goodbye."
            log "PrivGuard exited."
            exit 0
            ;;
        11)
            show_limitations
            pause
            return
            ;;
        20)
            action_license
            pause
            return
            ;;
    esac

    local action_func="${ACTIONS[$choice]:-}"
    local desc_func="desc_${choice}"

    if [[ -z "$action_func" ]]; then
        err "Invalid option."
        pause
        return
    fi

    clear
    echo -e "${CYAN}====================================================================${NC}"
    if declare -f "$desc_func" &>/dev/null; then
        "$desc_func"
    fi
    echo -e "${CYAN}====================================================================${NC}"
    echo ""
    if confirm "Do you want to continue?"; then
        echo ""
        "$action_func"
    else
        info "Cancelled — returning to the main menu."
    fi
    pause
}

# ----------------------------------------------------------------------------
# ENTRY POINT
# ----------------------------------------------------------------------------
ensure_tools
banner
maybe_self_install

while true; do
    if [[ $USE_WHIPTAIL -eq 1 ]]; then
        show_menu_whiptail
    else
        show_menu_plain
    fi
done
