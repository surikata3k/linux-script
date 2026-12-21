#!/usr/bin/env bash
# Interactive setup for a fresh Debian 13 (Trixie) server.
# Run as root: bash debian-setup.sh

set -uo pipefail

GITHUB_KEYS_USER="surikata3k"
DEFAULT_TIMEZONE="Europe/Madrid"
DEFAULT_LOCALE="en_US.UTF-8"
BASIC_PACKAGES=(
    curl wget net-tools dnsutils iputils-ping
    vim nano htop
    git unzip bash-completion tmux
)

PENDING_IFACE=""   # interface whose new config is applied on exit (SSH sessions)
RUN_ALL=0

# ---------------------------------------------------------------- helpers --

info()  { printf '\e[1;34m==>\e[0m %s\n' "$*"; }
ok()    { printf '\e[1;32m OK\e[0m %s\n' "$*"; }
warn()  { printf '\e[1;33m !!\e[0m %s\n' "$*"; }
error() { printf '\e[1;31mERR\e[0m %s\n' "$*" >&2; }

# ask "Question" "default" -> prints the answer (the prompt goes to stderr)
ask() {
    local reply
    if [[ -n ${2-} ]]; then
        read -r -p "$1 [$2]: " reply
    else
        read -r -p "$1: " reply
    fi
    printf '%s' "${reply:-${2-}}"
}

# confirm "Question" -> true on yes (default yes)
confirm() {
    local reply
    read -r -p "$1 [Y/n]: " reply
    [[ -z $reply || $reply =~ ^[Yy] ]]
}

apt_install() {
    DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"
}

# The user to configure: the one who ran sudo, or the first regular user.
default_user() {
    if [[ -n ${SUDO_USER-} && $SUDO_USER != root ]]; then
        printf '%s' "$SUDO_USER"
    else
        getent passwd | awk -F: '$3 >= 1000 && $3 < 65534 { print $1; exit }'
    fi
}

ask_user() {
    local user
    user=$(ask "$1" "$(default_user)")
    if [[ -z $user ]] || ! id "$user" &>/dev/null; then
        error "User '$user' does not exist."
        return 1
    fi
    printf '%s' "$user"
}

user_home() { getent passwd "$1" | cut -d: -f6; }

valid_ipv4() {
    local ip=$1 octet
    [[ $ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
    for octet in ${ip//./ }; do
        (( 10#$octet <= 255 )) || return 1
    done
}

# ------------------------------------------------------------------ steps --

step_update() {
    info "Updating the system"
    confirm "Run apt update and full-upgrade?" || return 0
    apt-get update || return 1
    DEBIAN_FRONTEND=noninteractive apt-get -y full-upgrade || return 1
    apt-get -y autoremove
    ok "System updated."
}

step_vmware() {
    info "VMware post-clone"
    if [[ $(systemd-detect-virt 2>/dev/null) != vmware ]]; then
        warn "This machine does not look like a VMware VM."
    fi

    if confirm "Regenerate the machine-id?"; then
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

    if compgen -G '/etc/ssh/ssh_host_*' >/dev/null && confirm "Regenerate the SSH host keys?"; then
        rm -f /etc/ssh/ssh_host_*
        ssh-keygen -A || return 1
        systemctl restart ssh
        ok "SSH host keys regenerated (clients will see a host key change warning)."
    fi

    # In "Run all" the hostname is asked in its own step.
    if (( ! RUN_ALL )); then
        step_hostname || return 1
    fi

    if dpkg -s open-vm-tools &>/dev/null; then
        ok "open-vm-tools is already installed."
    elif confirm "Install open-vm-tools?"; then
        apt_install open-vm-tools || return 1
        ok "open-vm-tools installed."
    fi
}

step_packages() {
    info "Basic packages: ${BASIC_PACKAGES[*]}"
    confirm "Install them?" || return 0
    apt-get update || return 1
    apt_install "${BASIC_PACKAGES[@]}" || return 1
    ok "Basic packages installed."
}

step_sudo() {
    info "sudo"
    local user
    user=$(ask_user "User to add to the sudo group") || return 1
    if ! command -v sudo &>/dev/null; then
        apt_install sudo || return 1
    fi
    usermod -aG sudo "$user" || return 1
    ok "$user is in the sudo group (log in again to use it)."
}

step_hostname() {
    info "Hostname (current: $(hostname))"
    local new old
    old=$(hostname)
    new=$(ask "New hostname" "$old")
    if [[ ! $new =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$ ]]; then
        error "Invalid hostname: $new"
        return 1
    fi
    hostnamectl set-hostname "$new" || return 1
    if grep -q '^127\.0\.1\.1[[:space:]]' /etc/hosts; then
        sed -i "s/^127\.0\.1\.1[[:space:]].*/127.0.1.1\t$new/" /etc/hosts
    else
        printf '127.0.1.1\t%s\n' "$new" >> /etc/hosts
    fi
    ok "Hostname set to $new."
}

step_locale() {
    info "Timezone (current: $(timedatectl show -p Timezone --value)) and locale (current: ${LANG:-unset})"
    local tz locale
    tz=$(ask "Timezone" "$DEFAULT_TIMEZONE")
    if [[ ! -e /usr/share/zoneinfo/$tz ]]; then
        error "Unknown timezone: $tz"
        return 1
    fi
    timedatectl set-timezone "$tz" || return 1
    ok "Timezone set to $tz."

    locale=$(ask "Locale" "$DEFAULT_LOCALE")
    dpkg -s locales &>/dev/null || apt_install locales || return 1
    if ! grep -q "^${locale} " /usr/share/i18n/SUPPORTED; then
        error "Unsupported locale: $locale"
        return 1
    fi
    if grep -q "^# *${locale} " /etc/locale.gen; then
        sed -i "s/^# *\(${locale} \)/\1/" /etc/locale.gen
    elif ! grep -q "^${locale} " /etc/locale.gen; then
        grep "^${locale} " /usr/share/i18n/SUPPORTED >> /etc/locale.gen
    fi
    locale-gen || return 1
    update-locale LANG="$locale" || return 1
    ok "Locale set to $locale (applies on the next login)."
}

apply_network() {
    local iface=$1
    ifdown --force "$iface" 2>/dev/null
    ip addr flush dev "$iface"
    ifup "$iface"
}

step_network() {
    info "Network"
    local ifaces=() iface i mode addr gw dns
    for i in /sys/class/net/*; do
        [[ ${i##*/} == lo ]] || ifaces+=("${i##*/}")
    done
    if (( ${#ifaces[@]} == 0 )); then
        error "No network interfaces found."
        return 1
    fi
    for i in "${!ifaces[@]}"; do
        printf '  %d) %-12s %s\n' "$((i + 1))" "${ifaces[i]}" \
            "$(ip -4 -o addr show dev "${ifaces[i]}" | awk '{ print $4 }' | paste -sd' ')"
    done
    i=$(ask "Interface" 1)
    if [[ ! $i =~ ^[0-9]+$ ]] || (( i < 1 || i > ${#ifaces[@]} )); then
        error "Invalid choice."
        return 1
    fi
    iface=${ifaces[i - 1]}

    mode=$(ask "1) DHCP  2) Static" 1)
    case $mode in
        1)
            ;;
        2)
            addr=$(ask "IP address with prefix (e.g. 192.168.1.10/24)")
            if [[ ! $addr =~ ^[0-9.]+/[0-9]{1,2}$ ]] || ! valid_ipv4 "${addr%/*}" \
                || (( 10#${addr#*/} < 1 || 10#${addr#*/} > 32 )); then
                error "Invalid address: $addr"
                return 1
            fi
            gw=$(ask "Gateway")
            valid_ipv4 "$gw" || { error "Invalid gateway: $gw"; return 1; }
            dns=$(ask "DNS servers (space separated)" "$gw")
            for i in $dns; do
                valid_ipv4 "$i" || { error "Invalid DNS server: $i"; return 1; }
            done
            ;;
        *)
            error "Invalid choice."
            return 1
            ;;
    esac

    cp -a /etc/network/interfaces "/etc/network/interfaces.bak.$(date +%Y%m%d%H%M%S)"
    {
        printf 'source /etc/network/interfaces.d/*\n\n'
        printf 'auto lo\niface lo inet loopback\n\n'
        printf 'allow-hotplug %s\n' "$iface"
        if [[ $mode == 1 ]]; then
            printf 'iface %s inet dhcp\n' "$iface"
        else
            printf 'iface %s inet static\n    address %s\n    gateway %s\n' "$iface" "$addr" "$gw"
            if command -v resolvconf &>/dev/null; then
                printf '    dns-nameservers %s\n' "$dns"
            fi
        fi
    } > /etc/network/interfaces

    if [[ $mode == 2 ]] && ! command -v resolvconf &>/dev/null; then
        cp -a /etc/resolv.conf /etc/resolv.conf.bak 2>/dev/null
        rm -f /etc/resolv.conf   # it may be a symlink
        for i in $dns; do printf 'nameserver %s\n' "$i"; done > /etc/resolv.conf
    fi
    ok "/etc/network/interfaces written (backup saved next to it)."

    if [[ -n ${SSH_CONNECTION-} ]]; then
        PENDING_IFACE=$iface
        warn "You are connected over SSH: the change will be applied when you exit this script."
        [[ $mode == 2 ]] && warn "Reconnect to ${addr%/*} afterwards."
    else
        apply_network "$iface" && ok "Network restarted on $iface."
    fi
}

step_ssh() {
    info "SSH"
    if ! dpkg -s openssh-server &>/dev/null; then
        apt_install openssh-server || return 1
    fi
    printf 'PermitRootLogin no\n' > /etc/ssh/sshd_config.d/10-debian-setup.conf
    sshd -t || { error "sshd configuration test failed."; return 1; }
    systemctl enable ssh &>/dev/null
    systemctl restart ssh || return 1
    ok "openssh-server running with root login disabled."

    confirm "Add the public keys from github.com/$GITHUB_KEYS_USER?" || return 0
    local user home keys key added=0
    user=$(ask_user "User that receives the keys") || return 1
    home=$(user_home "$user")
    command -v curl &>/dev/null || apt_install curl || return 1
    keys=$(curl -fsSL "https://github.com/$GITHUB_KEYS_USER.keys") || {
        error "Could not download the keys."
        return 1
    }
    install -d -m 700 -o "$user" -g "$(id -gn "$user")" "$home/.ssh"
    touch "$home/.ssh/authorized_keys"
    while IFS= read -r key; do
        [[ $key =~ ^(ssh-|ecdsa-|sk-) ]] || continue
        if ! grep -qxF "$key" "$home/.ssh/authorized_keys"; then
            printf '%s\n' "$key" >> "$home/.ssh/authorized_keys"
            (( added++ ))
        fi
    done <<< "$keys"
    chown "$user:$(id -gn "$user")" "$home/.ssh/authorized_keys"
    chmod 600 "$home/.ssh/authorized_keys"
    ok "$added new key(s) added to $home/.ssh/authorized_keys."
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
    chown "$owner:$(id -gn "$owner")" "$file"
}

step_prompt() {
    info "Prompt colours (root red, user green)"
    set_prompt /root/.bashrc 31 root
    ok "Root prompt is red."
    local user
    user=$(ask_user "User with a green prompt") || return 1
    set_prompt "$(user_home "$user")/.bashrc" 32 "$user"
    ok "$user prompt is green (applies on the next login)."
}

step_mdns() {
    info "mDNS (avahi)"
    apt_install avahi-daemon libnss-mdns || return 1
    systemctl enable --now avahi-daemon || return 1
    ok "Reachable as $(hostname).local"
}

STEPS=(step_update step_vmware step_packages step_sudo step_hostname
       step_locale step_network step_ssh step_prompt step_mdns)

run_step() {
    echo
    "$1" || error "Step failed."
}

step_all() {
    local s
    RUN_ALL=1
    for s in "${STEPS[@]}"; do
        run_step "$s"
    done
    RUN_ALL=0
}

quit() {
    if [[ -n $PENDING_IFACE ]]; then
        info "Applying the network change on $PENDING_IFACE (this SSH session will drop)."
        nohup setsid bash -c "sleep 2; $(declare -f apply_network); apply_network '$PENDING_IFACE'" \
            >/dev/null 2>&1 &
    fi
    exit 0
}

# ------------------------------------------------------------------- main --

if (( EUID != 0 )); then
    error "Run this script as root."
    exit 1
fi

. /etc/os-release
if [[ ${ID-} != debian || ${VERSION_ID-} != 13 ]]; then
    warn "This script is meant for Debian 13; this is ${PRETTY_NAME:-unknown}."
    confirm "Continue anyway?" || exit 1
fi

while true; do
    cat <<'EOF'

 Debian 13 setup
 ----------------
  1) Update system
  2) VMware post-clone
  3) Basic packages
  4) sudo
  5) Hostname
  6) Timezone & locale
  7) Network
  8) SSH
  9) Prompt colours
 10) mDNS
 11) Run all
 12) Exit
EOF
    read -r -p "Choice: " choice || quit
    case $choice in
        [1-9]|10) run_step "${STEPS[choice - 1]}" ;;
        11)       step_all ;;
        12)       quit ;;
        *)        warn "Invalid choice." ;;
    esac
done
