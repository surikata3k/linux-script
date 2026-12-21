#!/usr/bin/env bash
# Interactive setup for a fresh Debian 13 (Trixie) server.
# It runs apt update, asks the text questions, then the yes/no ones, shows a
# summary and only then does all the work.
# Run as root: bash debian-setup.sh

set -uo pipefail

# `su` (without `-`) keeps the user's PATH, which lacks the sbin directories.
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

GITHUB_KEYS_USER="surikata3k"
DEFAULT_TIMEZONE="Europe/Madrid"
DEFAULT_LOCALE="en_US.UTF-8"
DEFAULT_KEYBOARD="es cat"   # layout and variant: Catalan
BASIC_PACKAGES=(
    curl wget net-tools dnsutils iputils-ping
    vim nano htop
    git unzip bash-completion tmux
)
STEPS=(update vmware packages sudo hostname locale ssh prompt mdns grub lid)

# Each step <s> has up to four functions, run in this order for all the
# chosen steps: text_<s> (text questions), yn_<s> (yes/no questions),
# plan_<s> (summary lines) and do_<s> (the work).
DO_UPDATE=0
VM_MACHINE_ID=0 VM_HOST_KEYS=0 VM_HOSTNAME=0 VM_TOOLS=0
DO_PACKAGES=0
SUDO_TARGET=""
NEW_HOSTNAME=""
NEW_TIMEZONE="" NEW_LOCALE="" NEW_KEYBOARD=""
SSH_KEYS=0 SSH_KEYS_USER=""
PROMPT_USER=""
DO_GRUB=0 DO_LID=0

LAST_USER=""       # default for the next "which user" question
STEP_SET=""        # steps being run, space separated
SUMMARY=()         # what will be done, shown before applying

# ---------------------------------------------------------------- helpers --

info()  { printf '\e[1;34m==>\e[0m %s\n' "$*"; }
ok()    { printf '\e[1;32m OK\e[0m %s\n' "$*"; }
warn()  { printf '\e[1;33m !!\e[0m %s\n' "$*" >&2; }
error() { printf '\e[1;31mERR\e[0m %s\n' "$*" >&2; }

# ask VAR "Question" "default" [validator] - repeats until the validator accepts
ask() {
    local __var=$1 question=$2 default=${3-} check=${4-} reply
    while true; do
        if [[ -n $default ]]; then
            read -r -p "$question [$default]: " reply || { echo; exit 1; }
        else
            read -r -p "$question: " reply || { echo; exit 1; }
        fi
        reply=${reply:-$default}
        if [[ -z $check ]] || "$check" "$reply"; then
            printf -v "$__var" '%s' "$reply"
            return 0
        fi
        warn "Invalid value: '$reply'"
    done
}

# confirm "Question" -> true on yes (default yes)
confirm() {
    local reply
    read -r -p "$1 [Y/n]: " reply || { echo; exit 1; }
    [[ -z $reply || $reply =~ ^[Yy] ]]
}

plan() { SUMMARY+=("$*"); }

in_set() { [[ $STEP_SET == *" $1 "* ]]; }

apt_install() {
    DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"
}

# The user to configure: the last one chosen, the one who ran sudo, or the
# first regular user.
default_user() {
    if [[ -n $LAST_USER ]]; then
        printf '%s' "$LAST_USER"
    elif [[ -n ${SUDO_USER-} && $SUDO_USER != root ]]; then
        printf '%s' "$SUDO_USER"
    else
        getent passwd | awk -F: '$3 >= 1000 && $3 < 65534 { print $1; exit }'
    fi
}

# ask_user VAR "Question"
ask_user() {
    ask "$1" "$2" "$(default_user)" is_user
    LAST_USER=${!1}
}

user_home()  { getent passwd "$1" | cut -d: -f6; }
user_group() { id -gn "$1"; }

# ------------------------------------------------------------- validators --

is_user() { [[ -n $1 ]] && id "$1" &>/dev/null; }

valid_hostname() { [[ $1 =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$ ]]; }

valid_timezone() { [[ -n $1 && $1 != *..* && -f /usr/share/zoneinfo/$1 ]]; }

# Checked again after installing `locales` if the list is not there yet.
valid_locale() {
    [[ $1 =~ ^[A-Za-z0-9_.@-]+$ ]] || return 1
    [[ -r /usr/share/i18n/SUPPORTED ]] || return 0
    awk -v l="$1" '$1 == l { f = 1 } END { exit !f }' /usr/share/i18n/SUPPORTED
}

# "layout [variant]", checked against the XKB list when it is installed.
valid_keyboard() {
    local layout variant extra rules=/usr/share/X11/xkb/rules/base.lst
    read -r layout variant extra <<< "$1"
    [[ $layout =~ ^[a-z]+$ && -z $extra ]] || return 1
    [[ -z $variant || $variant =~ ^[A-Za-z0-9_-]+$ ]] || return 1
    [[ -r $rules ]] || return 0
    grep -qE "^  $layout " "$rules" || return 1
    [[ -z $variant ]] || grep -qE "^  $variant +$layout:" "$rules"
}

# ---------------------------------------------------------------- 1 update --

yn_update() {
    DO_UPDATE=0
    confirm "Upgrade the installed packages (apt full-upgrade)?" && DO_UPDATE=1
}

plan_update() {
    (( DO_UPDATE )) && plan "Upgrade the system (apt full-upgrade)"
}

do_update() {
    (( DO_UPDATE )) || return 0
    info "Upgrading the system"
    DEBIAN_FRONTEND=noninteractive apt-get -y full-upgrade || return 1
    apt-get -y autoremove
    ok "System updated."
}

# ------------------------------------------------------- 2 VMware post-clone --

text_vmware() {
    VM_HOSTNAME=0
    # When the Hostname step also runs, it asks the question itself.
    if ! in_set hostname; then
        VM_HOSTNAME=1
        text_hostname
    fi
}

yn_vmware() {
    if [[ $(systemd-detect-virt 2>/dev/null) != vmware ]]; then
        warn "This machine does not look like a VMware VM."
    fi
    VM_MACHINE_ID=0 VM_HOST_KEYS=0
    confirm "Regenerate the machine-id (VMware clone)?" && VM_MACHINE_ID=1
    if compgen -G '/etc/ssh/ssh_host_*' >/dev/null; then
        confirm "Regenerate the SSH host keys (VMware clone)?" && VM_HOST_KEYS=1
    fi
}

plan_vmware() {
    # The VMware guest tools are always installed.
    VM_TOOLS=0
    dpkg -s open-vm-tools &>/dev/null || VM_TOOLS=1
    (( VM_MACHINE_ID )) && plan "Regenerate the machine-id and drop old DHCP leases"
    (( VM_HOST_KEYS ))  && plan "Regenerate the SSH host keys"
    (( VM_HOSTNAME ))   && plan_hostname
    (( VM_TOOLS ))      && plan "Install open-vm-tools"
}

do_vmware() {
    if (( VM_MACHINE_ID )); then
        info "Regenerating the machine-id"
        rm -f /etc/machine-id
        systemd-machine-id-setup || return 1
        if [[ -e /var/lib/dbus/machine-id && ! -L /var/lib/dbus/machine-id ]]; then
            rm -f /var/lib/dbus/machine-id
            ln -s /etc/machine-id /var/lib/dbus/machine-id
        fi
        # DHCP client IDs and leases copied from the template
        rm -f /var/lib/dhcpcd/*.lease* /var/lib/dhcpcd/duid /var/lib/dhcp/*.leases
        ok "New machine-id: $(cat /etc/machine-id)"
    fi

    if (( VM_HOST_KEYS )); then
        info "Regenerating the SSH host keys"
        rm -f /etc/ssh/ssh_host_*
        ssh-keygen -A || return 1
        systemctl restart ssh
        ok "SSH host keys regenerated (clients will see a host key change warning)."
    fi

    if (( VM_HOSTNAME )); then
        do_hostname || return 1
    fi

    if (( VM_TOOLS )); then
        info "Installing open-vm-tools"
        apt_install open-vm-tools || return 1
        ok "open-vm-tools installed."
    fi
}

# --------------------------------------------------------- 3 basic packages --

yn_packages() {
    DO_PACKAGES=0
    info "Basic packages: ${BASIC_PACKAGES[*]}"
    confirm "Install the basic packages?" && DO_PACKAGES=1
}

plan_packages() {
    (( DO_PACKAGES )) && plan "Install basic packages"
}

do_packages() {
    (( DO_PACKAGES )) || return 0
    info "Installing basic packages"
    apt_install "${BASIC_PACKAGES[@]}" || return 1
    ok "Basic packages installed."
}

# ------------------------------------------------------------------- 4 sudo --

text_sudo() {
    ask_user SUDO_TARGET "User to add to the sudo group"
}

plan_sudo() {
    plan "Install sudo and add $SUDO_TARGET to the sudo group"
}

do_sudo() {
    info "Configuring sudo"
    if ! command -v sudo &>/dev/null; then
        apt_install sudo || return 1
    fi
    usermod -aG sudo "$SUDO_TARGET" || return 1
    ok "$SUDO_TARGET is in the sudo group (log in again to use it)."
}

# --------------------------------------------------------------- 5 hostname --

text_hostname() {
    ask NEW_HOSTNAME "Hostname" "$(hostname)" valid_hostname
}

plan_hostname() {
    plan "Set the hostname to $NEW_HOSTNAME"
}

do_hostname() {
    info "Setting the hostname"
    hostnamectl set-hostname "$NEW_HOSTNAME" || return 1
    if grep -q '^127\.0\.1\.1[[:space:]]' /etc/hosts; then
        sed -i "s/^127\.0\.1\.1[[:space:]].*/127.0.1.1\t$NEW_HOSTNAME/" /etc/hosts
    else
        printf '127.0.1.1\t%s\n' "$NEW_HOSTNAME" >> /etc/hosts
    fi
    ok "Hostname set to $NEW_HOSTNAME."
}

# ------------------------------------------------------ 6 timezone & locale --

text_locale() {
    ask NEW_TIMEZONE "Timezone" "$DEFAULT_TIMEZONE" valid_timezone
    ask NEW_LOCALE "Locale" "$DEFAULT_LOCALE" valid_locale
    ask NEW_KEYBOARD "Keyboard layout and variant" "$DEFAULT_KEYBOARD" valid_keyboard
}

plan_locale() {
    plan "Set the timezone to $NEW_TIMEZONE and the locale to $NEW_LOCALE"
    plan "Set the keyboard to $NEW_KEYBOARD"
}

do_locale() {
    info "Setting the timezone and locale"
    timedatectl set-timezone "$NEW_TIMEZONE" || return 1
    ok "Timezone set to $NEW_TIMEZONE."

    dpkg -s locales &>/dev/null || apt_install locales || return 1
    if ! valid_locale "$NEW_LOCALE"; then
        error "Unsupported locale: $NEW_LOCALE"
        return 1
    fi
    if grep -q "^# *${NEW_LOCALE} " /etc/locale.gen; then
        sed -i "s/^# *\(${NEW_LOCALE} \)/\1/" /etc/locale.gen
    elif ! grep -q "^${NEW_LOCALE} " /etc/locale.gen; then
        grep "^${NEW_LOCALE} " /usr/share/i18n/SUPPORTED >> /etc/locale.gen
    fi
    locale-gen || return 1
    update-locale LANG="$NEW_LOCALE" || return 1
    ok "Locale set to $NEW_LOCALE (applies on the next login)."

    local layout variant
    read -r layout variant <<< "$NEW_KEYBOARD"
    if ! dpkg -s keyboard-configuration console-setup &>/dev/null; then
        apt_install keyboard-configuration console-setup || return 1
    fi
    [[ -f /etc/default/keyboard ]] || printf 'XKBMODEL="pc105"\nXKBOPTIONS=""\nBACKSPACE="guess"\n' > /etc/default/keyboard
    set_keyboard_var XKBLAYOUT "$layout"
    set_keyboard_var XKBVARIANT "${variant-}"
    # Apply it to the console now; otherwise it applies on the next boot.
    systemctl restart keyboard-setup.service 2>/dev/null
    ok "Keyboard set to $NEW_KEYBOARD."
}

# set_keyboard_var NAME value - in /etc/default/keyboard
set_keyboard_var() {
    if grep -q "^$1=" /etc/default/keyboard; then
        sed -i "s/^$1=.*/$1=\"$2\"/" /etc/default/keyboard
    else
        printf '%s="%s"\n' "$1" "$2" >> /etc/default/keyboard
    fi
}

# -------------------------------------------------------------------- 7 SSH --

text_ssh() {
    ask_user SSH_KEYS_USER "User that receives the github.com/$GITHUB_KEYS_USER SSH keys"
}

yn_ssh() {
    SSH_KEYS=0
    confirm "Add the github.com/$GITHUB_KEYS_USER SSH keys to $SSH_KEYS_USER?" && SSH_KEYS=1
}

plan_ssh() {
    plan "Install openssh-server and disable root login"
    (( SSH_KEYS )) && plan "Add the github.com/$GITHUB_KEYS_USER keys to $SSH_KEYS_USER"
}

do_ssh() {
    info "Configuring SSH"
    if ! dpkg -s openssh-server &>/dev/null; then
        apt_install openssh-server || return 1
    fi
    printf 'PermitRootLogin no\n' > /etc/ssh/sshd_config.d/10-debian-setup.conf
    sshd -t || { error "sshd configuration test failed."; return 1; }
    systemctl enable ssh &>/dev/null
    systemctl restart ssh || return 1
    ok "openssh-server running with root login disabled."

    (( SSH_KEYS )) || return 0
    local home keys key added=0
    home=$(user_home "$SSH_KEYS_USER")
    command -v curl &>/dev/null || apt_install curl || return 1
    keys=$(curl -fsSL "https://github.com/$GITHUB_KEYS_USER.keys") || {
        error "Could not download the keys."
        return 1
    }
    install -d -m 700 -o "$SSH_KEYS_USER" -g "$(user_group "$SSH_KEYS_USER")" "$home/.ssh"
    touch "$home/.ssh/authorized_keys"
    while IFS= read -r key; do
        [[ $key =~ ^(ssh-|ecdsa-|sk-) ]] || continue
        if ! grep -qxF "$key" "$home/.ssh/authorized_keys"; then
            printf '%s\n' "$key" >> "$home/.ssh/authorized_keys"
            (( added++ ))
        fi
    done <<< "$keys"
    chown "$SSH_KEYS_USER:$(user_group "$SSH_KEYS_USER")" "$home/.ssh/authorized_keys"
    chmod 600 "$home/.ssh/authorized_keys"
    ok "$added new key(s) added to $home/.ssh/authorized_keys."
}

# ---------------------------------------------------------- 8 prompt colours --

text_prompt() {
    ask_user PROMPT_USER "User with a green prompt (root gets a red one)"
}

plan_prompt() {
    plan "Red prompt for root, green prompt for $PROMPT_USER"
}

# set_prompt <bashrc> <colour code> <owner>
set_prompt() {
    local file=$1 colour=$2 owner=$3
    touch "$file"
    sed -i '/^# >>> debian-setup prompt >>>$/,/^# <<< debian-setup prompt <<<$/d' "$file"
    cat >> "$file" <<EOF
# >>> debian-setup prompt >>>
PS1='\[\e[1;${colour}m\]\u@\h\[\e[0m\]:\[\e[1;34m\]\w\[\e[0m\]\\\$ '
# <<< debian-setup prompt <<<
EOF
    chown "$owner:$(user_group "$owner")" "$file"
}

do_prompt() {
    info "Setting the prompt colours"
    set_prompt /root/.bashrc 31 root
    set_prompt "$(user_home "$PROMPT_USER")/.bashrc" 32 "$PROMPT_USER"
    ok "Root prompt is red, $PROMPT_USER prompt is green (applies on the next login)."
}

# -------------------------------------------------------------------- 9 mDNS --

plan_mdns() {
    plan "Install avahi so the server answers as <hostname>.local"
}

do_mdns() {
    info "Installing mDNS (avahi)"
    apt_install avahi-daemon libnss-mdns || return 1
    systemctl enable --now avahi-daemon || return 1
    ok "Reachable as $(hostname).local"
}

# ----------------------------------------------------------- 10 GRUB timeout --

yn_grub() {
    DO_GRUB=0
    if [[ ! -f /etc/default/grub ]]; then
        warn "/etc/default/grub not found; skipping the GRUB timeout."
        return 0
    fi
    confirm "Set the GRUB menu timeout to 0 seconds?" && DO_GRUB=1
}

plan_grub() {
    (( DO_GRUB )) && plan "Set the GRUB timeout to 0 seconds"
}

do_grub() {
    (( DO_GRUB )) || return 0
    info "Setting the GRUB timeout"
    cp -a /etc/default/grub /etc/default/grub.bak
    if grep -q '^GRUB_TIMEOUT=' /etc/default/grub; then
        sed -i 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=0/' /etc/default/grub
    else
        printf 'GRUB_TIMEOUT=0\n' >> /etc/default/grub
    fi
    update-grub || return 1
    ok "GRUB timeout set to 0 seconds (backup in /etc/default/grub.bak)."
}

# --------------------------------------------------------------- 11 lid close --

yn_lid() {
    DO_LID=0
    confirm "Keep the machine running when the lid is closed?" && DO_LID=1
}

plan_lid() {
    (( DO_LID )) && plan "Do not suspend when the lid is closed"
}

do_lid() {
    (( DO_LID )) || return 0
    info "Ignoring the lid switch"
    mkdir -p /etc/systemd/logind.conf.d
    cat > /etc/systemd/logind.conf.d/10-debian-setup.conf <<'EOF'
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
EOF
    # logind re-reads its configuration on SIGHUP without closing sessions.
    systemctl kill -s HUP systemd-logind || return 1
    ok "Closing the lid no longer suspends the machine."
}

# ------------------------------------------------------------------- main --

# phase <prefix> step... - run <prefix>_<step> for the steps that have one
phase() {
    local prefix=$1 s
    shift
    for s; do
        if declare -F "${prefix}_$s" >/dev/null; then
            "${prefix}_$s"
        fi
    done
}

# run_steps step... - text questions (hostname first), yes/no questions,
# summary, the work, and finally a reboot: automatic when every step worked,
# asked when one failed
run_steps() {
    local s line first=() rest=() failed=()
    STEP_SET=" $* "
    SUMMARY=()
    # The hostname is asked by the Hostname step, or by VMware when it runs alone.
    for s; do
        if [[ $s == hostname || $s == vmware ]]; then first+=("$s"); else rest+=("$s"); fi
    done
    echo
    phase text "${first[@]}" "${rest[@]}"
    echo
    phase yn "$@"
    phase plan "$@"

    echo
    if (( ${#SUMMARY[@]} == 0 )); then
        info "Nothing to do."
        return 0
    fi
    info "Summary:"
    for line in "${SUMMARY[@]}"; do
        printf '    - %s\n' "$line"
    done
    if ! confirm "Apply these changes?"; then
        warn "Nothing was changed."
        return 0
    fi

    for s; do
        echo
        if ! "do_$s"; then
            error "Step '$s' failed."
            failed+=("$s")
        fi
    done
    echo

    if (( ${#failed[@]} == 0 )); then
        ok "Finished without errors."
        info "Rebooting in 5 seconds (Ctrl+C to cancel)..."
        sleep 5
        systemctl reboot
        exit 0
    fi
    error "These steps failed: ${failed[*]}"
    if confirm "Reboot anyway?"; then
        systemctl reboot
        exit 0
    fi
}

if (( EUID != 0 )); then
    error "Run this script as root."
    exit 1
fi

. /etc/os-release
if [[ ${ID-} != debian || ${VERSION_ID-} != 13 ]]; then
    warn "This script is meant for Debian 13; this is ${PRETTY_NAME:-unknown}."
    confirm "Continue anyway?" || exit 1
fi

info "Updating the package lists"
apt-get update || warn "apt update failed; package installs may fail."

while true; do
    cat <<'EOF'

 Debian 13 setup
 ----------------
  1) Update system
  2) VMware post-clone
  3) Basic packages
  4) sudo
  5) Hostname
  6) Timezone, locale & keyboard
  7) SSH
  8) Prompt colours
  9) mDNS
 10) GRUB timeout 0
 11) Lid close: no suspend
 12) Run all
 13) Exit
EOF
    read -r -p "Choice: " choice || exit 0
    case $choice in
        [1-9]|1[01]) run_steps "${STEPS[choice - 1]}" ;;
        12)          run_steps "${STEPS[@]}" ;;
        13)          exit 0 ;;
        *)           warn "Invalid choice." ;;
    esac
done
