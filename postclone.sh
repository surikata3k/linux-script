#!/usr/bin/env bash
#
# FICHERO GENERADO por build.sh a partir de src/postclone.sh y src/comun.sh.
# No lo edites aquí: edita src/ y ejecuta ./build.sh.
# =============================================================================
#  postclone.sh — Configura una VM Ubuntu Desktop / Ubuntu Server / Debian
#                 acabada de clonar amb VMware Workstation.
#
#  Ús (directament des de GitHub):
#    wget -qO- https://raw.githubusercontent.com/surikata3k/linux-script/main/postclone.sh | sudo bash
#    wget -qO- .../postclone.sh | sudo bash -s -- -n web01 --tot   # sense preguntes
#
#  Ús (fitxer local):
#    sudo ./postclone.sh                    # menú interactiu
#    sudo ./postclone.sh -n web01 --tot     # tot, sense preguntes
#    sudo ./postclone.sh -h                 # ajuda
# =============================================================================

if [ -z "${BASH_VERSION:-}" ]; then
    echo "Executa'l amb bash:  sudo bash postclone.sh" >&2
    exit 1
fi

# Amb "wget ... | bash" l'entrada estàndard és el propi script: les preguntes
# es fan sempre a /dev/tty.
hay_tty() { { : </dev/tty; } 2>/dev/null; }

set -uo pipefail

VERSIO="1.0"
MARCA_INI="# >>> postclone >>>"
MARCA_FI="# <<< postclone <<<"
BAK_DIR="/var/backups/postclone/$(date +%F_%H%M%S)"
TITOL="Post-clonatge VM"
URL_SCRIPT="https://raw.githubusercontent.com/surikata3k/linux-script/main/postclone.sh"

if [[ -t 1 ]]; then
    C_R=$'\e[1;31m'; C_V=$'\e[1;32m'; C_G=$'\e[1;33m'; C_B=$'\e[1;34m'; C_0=$'\e[0m'
else
    C_R=""; C_V=""; C_G=""; C_B=""; C_0=""
fi

info()  { echo "${C_B}==>${C_0} $*"; }
ok()    { echo "${C_V}[OK]${C_0} $*"; }
avis()  { echo "${C_G}[AVÍS]${C_0} $*"; }
error() { echo "${C_R}[ERROR]${C_0} $*" >&2; }

RESULTATS=()
resultat() { RESULTATS+=("$1|$2"); }   # $1 = OK/ERROR/SALTAT, $2 = text

# -----------------------------------------------------------------------------
#  Opcions disponibles (ordre del menú)
# -----------------------------------------------------------------------------
OPC_ORDRE=(nom identitat mdns ipfixa rootssh rootvermell ssh issue apagar)
declare -A OPC_DESC=(
    [nom]="Canviar el nom de la màquina"
    [identitat]="Regenerar machine-id i claus SSH (recomanat en clons)"
    [mdns]="mDNS (avahi): accessible com a <nom>.local"
    [ipfixa]="Fixar com a estàtica la IP rebuda per DHCP"
    [rootssh]="Desactivar l'accés de root per SSH"
    [rootvermell]="Prompt de la consola de root en vermell"
    [ssh]="Instal·lar openssh-server"
    [issue]="Mostrar la IP abans del login (/etc/issue)"
    [apagar]="Poder apagar sense login (VMware / Ctrl+Alt+Supr)"
)
declare -A SEL=()
NOU_NOM=""
INTERACTIU=1

# -----------------------------------------------------------------------------
#  Utilitats
# -----------------------------------------------------------------------------
te_whiptail() { [[ $INTERACTIU -eq 1 ]] && command -v whiptail &>/dev/null; }

# whiptail dibuixa a stdout i retorna la resposta per stderr
wt() { whiptail --title "$TITOL" "$@" 2>&1 >/dev/tty </dev/tty; }

demana_text() {   # $1 = pregunta, $2 = valor per defecte  → escriu la resposta
    local r
    if te_whiptail; then
        r=$(wt --inputbox "$1" 14 74 "$2") || return 1
    else
        read -rp "$1 [$2]: " r </dev/tty || return 1
        r=${r:-$2}
    fi
    printf '%s' "$r"
}

confirma() {      # $1 = pregunta
    if te_whiptail; then
        wt --yesno "$1" 18 74
    else
        local r
        read -rp "$1 [s/N]: " r </dev/tty || return 1
        [[ $r =~ ^[sSyY] ]]
    fi
}

instal_lat() { [[ $(dpkg-query -W -f='${Status}' "$1" 2>/dev/null) == "install ok installed" ]]; }

APT_ACTUALITZAT=0
instal_la() {
    local falten=() p
    for p in "$@"; do instal_lat "$p" || falten+=("$p"); done
    [[ ${#falten[@]} -eq 0 ]] && return 0
    info "Instal·lant: ${falten[*]}"
    if [[ $APT_ACTUALITZAT -eq 0 ]]; then
        apt-get update -qq || { error "apt-get update ha fallat (hi ha xarxa?)"; return 1; }
        APT_ACTUALITZAT=1
    fi
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${falten[@]}"
}

# Afegeix (o substitueix) un bloc delimitat per marques dins d'un fitxer
posa_bloc() {     # $1 = fitxer, $2 = contingut
    local f=$1
    touch "$f"
    sed -i "/^${MARCA_INI}\$/,/^${MARCA_FI}\$/d" "$f"
    printf '%s\n%s\n%s\n' "$MARCA_INI" "$2" "$MARCA_FI" >> "$f"
}

fes_backup() {    # $1 = fitxer
    [[ -e $1 ]] || return 0
    mkdir -p "$BAK_DIR"
    cp -a "$1" "$BAK_DIR/"
}

es_escriptori() { instal_lat gnome-shell || instal_lat xserver-xorg-core || instal_lat xwayland; }

# -----------------------------------------------------------------------------
#  1. Nom de la màquina
# -----------------------------------------------------------------------------
fer_nom() {
    local vell nou=$NOU_NOM
    vell=$(hostname)
    if [[ -z $nou ]]; then
        nou=$(demana_text "Nom nou de la màquina (actual: $vell):" "$vell") || { resultat SALTAT "Nom (cancel·lat)"; return; }
    fi
    nou=${nou,,}
    if [[ ! $nou =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]]; then
        error "Nom no vàlid: '$nou' (només lletres, xifres i guions; sense punts)"
        resultat ERROR "Nom: '$nou' no vàlid"; return
    fi
    if [[ $nou == "$vell" ]]; then
        resultat SALTAT "Nom: ja era '$vell'"; return
    fi

    info "Canviant el nom: $vell → $nou"
    fes_backup /etc/hosts
    hostnamectl set-hostname "$nou" 2>/dev/null || { echo "$nou" > /etc/hostname; hostname "$nou"; }

    if grep -qE '^127\.0\.1\.1[[:space:]]' /etc/hosts; then
        sed -i -E "s/^127\.0\.1\.1[[:space:]].*/127.0.1.1\t$nou/" /etc/hosts
    else
        sed -i "/^127\.0\.0\.1/a 127.0.1.1\t$nou" /etc/hosts
    fi

    # Ubuntu Server porta cloud-init, que pot tornar a posar el nom vell en arrencar
    if [[ -d /etc/cloud/cloud.cfg.d ]]; then
        echo "preserve_hostname: true" > /etc/cloud/cloud.cfg.d/99-postclone-hostname.cfg
    fi

    ok "Nom canviat a '$nou'"
    resultat OK "Nom: $vell → $nou"
}

# -----------------------------------------------------------------------------
#  2. Regenerar identitat (machine-id + claus SSH del servidor)
#     Els clons comparteixen machine-id → systemd-networkd demana la MATEIXA IP
#     per DHCP que la VM original. També comparteixen les claus SSH.
# -----------------------------------------------------------------------------
renova_dhcp() {
    local ifc
    ifc=$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')
    info "Renovant la concessió DHCP${ifc:+ de $ifc}..."
    if systemctl is-active -q NetworkManager 2>/dev/null; then
        nmcli networking off; sleep 2; nmcli networking on
    elif systemctl is-active -q systemd-networkd 2>/dev/null; then
        rm -f /var/lib/systemd/network/*lease* 2>/dev/null
        systemctl restart systemd-networkd
        [[ -n $ifc ]] && networkctl renew "$ifc" &>/dev/null
    elif [[ -n $ifc ]] && command -v dhclient &>/dev/null; then
        dhclient -r "$ifc" &>/dev/null; dhclient "$ifc" &>/dev/null
    fi
    local _
    for _ in $(seq 1 20); do
        [[ -n $(ip -4 route show default 2>/dev/null) ]] && break
        sleep 1
    done
    ip -4 -o addr show scope global | awk '{print "    " $2 ": " $4}'
}

fer_identitat() {
    info "Regenerant /etc/machine-id"
    rm -f /etc/machine-id
    systemd-machine-id-setup >/dev/null || dbus-uuidgen --ensure=/etc/machine-id
    if [[ -d /var/lib/dbus ]]; then
        rm -f /var/lib/dbus/machine-id
        ln -s /etc/machine-id /var/lib/dbus/machine-id
    fi
    ok "machine-id nou: $(cat /etc/machine-id)"

    if instal_lat openssh-server; then
        info "Regenerant les claus SSH del servidor"
        mkdir -p "$BAK_DIR/ssh"
        cp -a /etc/ssh/ssh_host_* "$BAK_DIR/ssh/" 2>/dev/null
        rm -f /etc/ssh/ssh_host_*
        ssh-keygen -A >/dev/null
        systemctl try-reload-or-restart ssh 2>/dev/null
        ok "Claus SSH noves (al Windows potser hauràs de fer: ssh-keygen -R <ip>)"
    fi

    renova_dhcp
    resultat OK "Identitat: machine-id i claus SSH regenerades"
}

# -----------------------------------------------------------------------------
#  3. mDNS (avahi)
# -----------------------------------------------------------------------------
fer_mdns() {
    instal_la avahi-daemon libnss-mdns || { resultat ERROR "mDNS: no s'ha pogut instal·lar avahi"; return; }
    systemctl enable --now avahi-daemon &>/dev/null
    systemctl restart avahi-daemon       # perquè anunciï el nom nou
    ok "mDNS actiu: $(hostname).local"
    resultat OK "mDNS: accessible com a $(hostname).local"
}

# -----------------------------------------------------------------------------
#  4. Instal·lar openssh-server
# -----------------------------------------------------------------------------
fer_ssh() {
    instal_la openssh-server || { resultat ERROR "SSH: no s'ha pogut instal·lar"; return; }
    systemctl enable --now ssh &>/dev/null || systemctl enable --now ssh.socket &>/dev/null
    ok "openssh-server instal·lat i actiu"
    resultat OK "openssh-server instal·lat"
}

# -----------------------------------------------------------------------------
#  5. Desactivar root per SSH
# -----------------------------------------------------------------------------
fer_rootssh() {
    local cfg=/etc/ssh/sshd_config
    mkdir -p /etc/ssh/sshd_config.d
    if [[ ! -f $cfg ]] || grep -qE '^[[:space:]]*Include[[:space:]]+/etc/ssh/sshd_config\.d/\*\.conf' "$cfg"; then
        # A sshd val el PRIMER valor que llegeix: per això el fitxer comença per 00-
        cat > /etc/ssh/sshd_config.d/00-postclone.conf <<'EOF'
# Generat per postclone.sh
PermitRootLogin no
EOF
    else
        fes_backup "$cfg"
        sed -i -E 's/^[[:space:]]*#?[[:space:]]*PermitRootLogin.*/PermitRootLogin no/' "$cfg"
        grep -q '^PermitRootLogin no' "$cfg" || echo "PermitRootLogin no" >> "$cfg"
    fi

    if instal_lat openssh-server; then
        if sshd -t 2>/dev/null; then
            systemctl try-reload-or-restart ssh 2>/dev/null
            ok "Accés de root per SSH desactivat ($(sshd -T 2>/dev/null | awk '/^permitrootlogin/{print $2}'))"
            resultat OK "SSH: PermitRootLogin no"
        else
            error "La configuració de sshd té errors (revisa-la amb: sshd -t)"
            resultat ERROR "SSH: sshd -t ha fallat"
        fi
    else
        avis "openssh-server no està instal·lat; la configuració s'aplicarà quan l'instal·lis"
        resultat OK "SSH: PermitRootLogin no (preparat)"
    fi
}

# -----------------------------------------------------------------------------
#  6. Prompt de root en vermell
# -----------------------------------------------------------------------------
fer_rootvermell() {
    local bloc
    bloc=$(cat <<'EOF'
# Prompt de root en vermell
PS1='\[\e[1;31m\]\u@\h:\w\$\[\e[0m\] '
EOF
)
    posa_bloc /root/.bashrc "$bloc"
    ok "Prompt de root en vermell (obre una consola nova de root per veure-ho)"
    resultat OK "Prompt de root en vermell"
}

# -----------------------------------------------------------------------------
#  7. IP a /etc/issue
# -----------------------------------------------------------------------------
fer_issue() {
    [[ -f /etc/issue.postclone-orig ]] || cp -a /etc/issue /etc/issue.postclone-orig 2>/dev/null
    local cap
    cap=$(head -n1 /etc/issue.postclone-orig 2>/dev/null)
    [[ -z $cap ]] && cap="${PRETTY_NAME:-Linux} \\n \\l"

    # Escapes d'agetty:  \n = nom de la màquina   \4 = IPv4   \l = terminal
    {
        printf '%s\n\n' "$cap"
        printf '%s\n'   '  Nom:   \n   (mDNS: \n.local)'
        printf '%s\n\n' '  IPv4:  \4'
    } > /etc/issue

    agetty --reload &>/dev/null || true
    ok "/etc/issue mostra el nom i la IP (original desat a /etc/issue.postclone-orig)"
    es_escriptori && avis "A l'escriptori es veu a les consoles de text (Ctrl+Alt+F3), no a la pantalla gràfica de login"
    resultat OK "/etc/issue amb la IP"
}

# -----------------------------------------------------------------------------
#  8. Apagar sense login
# -----------------------------------------------------------------------------
fer_apagar() {
    # a) open-vm-tools: permet "VM > Power > Shut Down Guest" des de VMware
    if [[ $(systemd-detect-virt 2>/dev/null) == "vmware" ]]; then
        local pk=(open-vm-tools)
        es_escriptori && pk+=(open-vm-tools-desktop)
        if instal_la "${pk[@]}"; then
            systemctl enable --now open-vm-tools &>/dev/null
            ok "open-vm-tools actiu → VMware: VM > Power > Shut Down Guest"
        else
            avis "No s'ha pogut instal·lar open-vm-tools"
        fi
    else
        avis "No sembla una VM de VMware; no s'instal·la open-vm-tools"
    fi

    # b) Ctrl+Alt+Supr (a VMware: Ctrl+Alt+Insert) → apagar en lloc de reiniciar
    ln -sf /lib/systemd/system/poweroff.target /etc/systemd/system/ctrl-alt-del.target
    systemctl daemon-reload
    ok "Ctrl+Alt+Supr a la consola → apagar"

    # c) Botó d'engegada ACPI → apagar (s'aplica en el proper reinici)
    mkdir -p /etc/systemd/logind.conf.d
    cat > /etc/systemd/logind.conf.d/50-postclone.conf <<'EOF'
# Generat per postclone.sh
[Login]
HandlePowerKey=poweroff
EOF
    ok "Botó d'engegada → apagar (actiu després de reiniciar)"
    resultat OK "Apagada sense login (open-vm-tools, Ctrl+Alt+Supr, botó ACPI)"
}

# -----------------------------------------------------------------------------
#  9. Fixar la IP de DHCP com a estàtica
# -----------------------------------------------------------------------------
IFACE=""; IPCIDR=""; GW=""; DNS=""

detecta_xarxa() {
    IFACE=$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')
    GW=$(ip -4 route show default 2>/dev/null | awk '{print $3; exit}')
    [[ -n $IFACE ]] && IPCIDR=$(ip -4 -o addr show dev "$IFACE" scope global | awk '{print $4; exit}')
    DNS=""
    if [[ -n $IFACE ]] && command -v resolvectl &>/dev/null; then
        DNS=$(resolvectl dns "$IFACE" 2>/dev/null | sed 's/^[^:]*://' | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' | xargs)
    fi
    [[ -z $DNS ]] && DNS=$(awk '/^nameserver/ && $2 !~ /^127\./ && $2 ~ /^[0-9.]+$/ {print $2}' /etc/resolv.conf 2>/dev/null | xargs)
    [[ -z $DNS ]] && DNS=$GW
}

ip_networkmanager() {
    local con=$1
    info "Configurant amb NetworkManager (connexió '$con')"
    nmcli connection modify "$con" \
        ipv4.method manual ipv4.addresses "$IPCIDR" ipv4.gateway "$GW" \
        ipv4.dns "${DNS// /,}" ipv4.ignore-auto-dns yes || return 1
    nmcli connection up "$con" >/dev/null
}

ip_netplan() {
    info "Configurant amb netplan"
    local f nova
    mkdir -p "$BAK_DIR/netplan"
    for f in /etc/netplan/*.yaml; do [[ -e $f ]] && mv "$f" "$BAK_DIR/netplan/"; done

    nova=0
    dpkg --compare-versions "$(dpkg-query -W -f='${Version}' netplan.io 2>/dev/null || echo 0)" ge 0.103 && nova=1

    {
        echo "# Generat per postclone.sh el $(date '+%F %T')"
        echo "# Originals a $BAK_DIR/netplan"
        echo "network:"
        echo "  version: 2"
        echo "  renderer: networkd"
        echo "  ethernets:"
        echo "    $IFACE:"
        echo "      dhcp4: false"
        echo "      addresses: [$IPCIDR]"
        if [[ $nova -eq 1 ]]; then
            echo "      routes:"
            echo "        - to: default"
            echo "          via: $GW"
        else
            echo "      gateway4: $GW"
        fi
        echo "      nameservers:"
        echo "        addresses: [${DNS// /, }]"
    } > /etc/netplan/01-postclone.yaml
    chmod 600 /etc/netplan/01-postclone.yaml

    # Que cloud-init no torni a escriure la configuració de xarxa
    if [[ -d /etc/cloud/cloud.cfg.d ]]; then
        echo "network: {config: disabled}" > /etc/cloud/cloud.cfg.d/99-postclone-network.cfg
    fi

    if netplan generate; then
        netplan apply
    else
        error "netplan generate ha fallat; restaurant la configuració anterior"
        rm -f /etc/netplan/01-postclone.yaml
        mv "$BAK_DIR"/netplan/*.yaml /etc/netplan/
        return 1
    fi
}

ip_ifupdown() {
    info "Configurant amb ifupdown (/etc/network/interfaces)"
    local f
    fes_backup /etc/network/interfaces

    # Treu la interfície mentre encara és DHCP (allibera dhclient)
    ifdown "$IFACE" &>/dev/null || pkill -f "dhclient.*$IFACE" 2>/dev/null
    ip addr flush dev "$IFACE" scope global 2>/dev/null

    # Configuracions de la mateixa interfície a interfaces.d → a la còpia de seguretat
    for f in /etc/network/interfaces.d/*; do
        [[ -f $f ]] && grep -qE "^[[:space:]]*iface[[:space:]]+${IFACE}[[:space:]]" "$f" && mv "$f" "$BAK_DIR/"
    done

    awk -v ifc="$IFACE" '
        $1 == "iface" { skip = ($2 == ifc) }
        $1 == "auto" || $1 ~ /^allow-/ {
            skip = 0; linia = $1; n = 0
            for (i = 2; i <= NF; i++) if ($i != ifc) { linia = linia " " $i; n++ }
            if (n > 0) print linia
            next
        }
        $1 == "mapping" || $1 ~ /^source/ { skip = 0 }
        !skip { print }
    ' "$BAK_DIR/interfaces" > /etc/network/interfaces

    cat >> /etc/network/interfaces <<EOF

# Generat per postclone.sh el $(date '+%F %T')
auto $IFACE
iface $IFACE inet static
    address $IPCIDR
    gateway $GW
    dns-nameservers $DNS
EOF

    # Sense resolvconf, dns-nameservers no fa res: escrivim resolv.conf
    if [[ ! -L /etc/resolv.conf ]] && ! command -v resolvconf &>/dev/null; then
        fes_backup /etc/resolv.conf
        { echo "# Generat per postclone.sh"; for f in $DNS; do echo "nameserver $f"; done; } > /etc/resolv.conf
    fi

    ifup "$IFACE"
}

fer_ipfixa() {
    detecta_xarxa
    if [[ -z $IFACE || -z $IPCIDR || -z $GW ]]; then
        error "No s'ha pogut detectar la configuració de xarxa actual (hi ha IP per DHCP?)"
        resultat ERROR "IP fixa: no s'ha detectat la xarxa"; return
    fi

    if [[ $INTERACTIU -eq 1 ]]; then
        local nota=""
        local oct=${IPCIDR%/*}; oct=${oct##*.}
        (( oct >= 128 )) && nota=$'\n\nCompte: a VMnet8 (NAT) el rang DHCP sol ser .128-.254.\nUna IP fixa fora del rang (.3-.127) evita conflictes.'
        IPCIDR=$(demana_text "Interfície: $IFACE\nAdreça IP/màscara:$nota" "$IPCIDR") || { resultat SALTAT "IP fixa (cancel·lat)"; return; }
        GW=$(demana_text "Porta d'enllaç:" "$GW")            || { resultat SALTAT "IP fixa (cancel·lat)"; return; }
        DNS=$(demana_text "Servidors DNS (separats per espais):" "$DNS") || { resultat SALTAT "IP fixa (cancel·lat)"; return; }
        DNS=$(echo "${DNS//,/ }" | xargs)
        confirma "S'aplicarà aquesta configuració estàtica:

  Interfície:  $IFACE
  IP/màscara:  $IPCIDR
  Gateway:     $GW
  DNS:         $DNS

Si estàs connectat per SSH, la connexió es pot tallar un moment.
Continuar?" || { resultat SALTAT "IP fixa (cancel·lat)"; return; }
    fi

    if [[ ! $IPCIDR =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}/[0-9]{1,2}$ ]]; then
        error "Format d'IP no vàlid: $IPCIDR (ex: 192.168.80.50/24)"
        resultat ERROR "IP fixa: format no vàlid"; return
    fi

    local con="" rc=1
    if command -v nmcli &>/dev/null && systemctl is-active -q NetworkManager 2>/dev/null; then
        con=$(nmcli -g GENERAL.CONNECTION device show "$IFACE" 2>/dev/null)
    fi

    if [[ -n $con ]]; then
        ip_networkmanager "$con"; rc=$?
    elif command -v netplan &>/dev/null && [[ -d /etc/netplan ]]; then
        ip_netplan; rc=$?
    elif [[ -f /etc/network/interfaces ]]; then
        ip_ifupdown; rc=$?
    else
        error "No s'ha trobat cap gestor de xarxa conegut (NetworkManager, netplan, ifupdown)"
    fi

    sleep 2
    if [[ $rc -eq 0 ]] && grep -q " ${IPCIDR%/*}/" <<<"$(ip -4 -o addr show dev "$IFACE")"; then
        ok "IP estàtica $IPCIDR a $IFACE (gw $GW, dns $DNS)"
        resultat OK "IP fixa: $IPCIDR a $IFACE"
    else
        error "Alguna cosa ha fallat aplicant la IP. Còpies de seguretat a $BAK_DIR"
        resultat ERROR "IP fixa: revisa la xarxa (còpies a $BAK_DIR)"
    fi
}

# -----------------------------------------------------------------------------
#  Menú i arguments
# -----------------------------------------------------------------------------
ajuda() {
    cat <<EOF
postclone.sh v$VERSIO — configura una VM Ubuntu/Debian després de clonar-la

Ús:  sudo bash postclone.sh               (menú interactiu)
     sudo bash postclone.sh [opcions]     (sense preguntes)

     Des de GitHub:
     wget -qO- $URL_SCRIPT | sudo bash
     wget -qO- $URL_SCRIPT | sudo bash -s -- [opcions]

Opcions:
  -n, --nom NOM       Canvia el nom de la màquina
      --identitat     Regenera machine-id i claus SSH (i renova el DHCP)
      --mdns          Instal·la avahi (accés com a NOM.local)
      --ip-fixa       Fixa com a estàtica la IP actual de DHCP
      --no-root-ssh   Desactiva l'accés de root per SSH
      --root-vermell  Prompt de root en vermell
      --ssh           Instal·la openssh-server
      --issue         Mostra la IP a la pantalla de login de consola
      --apagar        Permet apagar sense login (open-vm-tools, Ctrl+Alt+Supr)
  -a, --tot           Tot l'anterior (el nom només si dones -n)
  -h, --help          Aquesta ajuda

Exemple:  sudo bash postclone.sh -n web01 --tot
EOF
}

menu() {
    local opcions="" k
    if te_whiptail; then
        local args=()
        for k in "${OPC_ORDRE[@]}"; do args+=("$k" "${OPC_DESC[$k]}" ON); done
        opcions=$(wt --separate-output \
            --checklist "Màquina: $(hostname)  ·  ${PRETTY_NAME:-Linux}\n\nEspai = marcar/desmarcar   Enter = acceptar" \
            20 76 "${#OPC_ORDRE[@]}" "${args[@]}") || { echo "Cancel·lat."; exit 0; }
        for k in $opcions; do SEL[$k]=1; done
    else
        echo "Màquina: $(hostname) · ${PRETTY_NAME:-Linux}"
        local r
        for k in "${OPC_ORDRE[@]}"; do
            read -rp "  ${OPC_DESC[$k]}? [S/n]: " r </dev/tty || r=""
            [[ $r =~ ^[nN] ]] || SEL[$k]=1
        done
    fi
}

llegeix_args() {
    INTERACTIU=0
    while [[ $# -gt 0 ]]; do
        case $1 in
            -n|--nom)       NOU_NOM=${2:-}; SEL[nom]=1; shift ;;
            --identitat)    SEL[identitat]=1 ;;
            --mdns)         SEL[mdns]=1 ;;
            --ip-fixa)      SEL[ipfixa]=1 ;;
            --no-root-ssh)  SEL[rootssh]=1 ;;
            --root-vermell) SEL[rootvermell]=1 ;;
            --ssh)          SEL[ssh]=1 ;;
            --issue)        SEL[issue]=1 ;;
            --apagar)       SEL[apagar]=1 ;;
            -a|--tot)       for k in identitat mdns ipfixa rootssh rootvermell ssh issue apagar; do SEL[$k]=1; done ;;
            -h|--help)      ajuda; exit 0 ;;
            *)              error "Opció desconeguda: $1"; ajuda; exit 1 ;;
        esac
        shift
    done
    if [[ -n ${SEL[nom]:-} && -z $NOU_NOM ]]; then
        error "--nom necessita un valor"; exit 1
    fi
}

# -----------------------------------------------------------------------------
#  Programa principal
# -----------------------------------------------------------------------------
if [[ ${1:-} == "-h" || ${1:-} == "--help" ]]; then ajuda; exit 0; fi

if [[ $EUID -ne 0 ]]; then
    error "Cal executar-lo com a root (amb sudo o des de su -)"
    exit 1
fi

# shellcheck disable=SC1091
[[ -f /etc/os-release ]] && . /etc/os-release
case ${ID:-} in
    ubuntu|debian) ;;
    *) avis "Sistema no provat (${PRETTY_NAME:-desconegut}). Pensat per a Ubuntu i Debian." ;;
esac

if [[ $# -gt 0 ]]; then
    llegeix_args "$@"
elif hay_tty; then
    menu
else
    error "No hi ha cap terminal per mostrar el menú: indica les opcions (-h per veure-les)."
    exit 1
fi

if [[ ${#SEL[@]} -eq 0 ]]; then
    echo "No has triat res."; exit 0
fi

# Ordre d'execució: primer el nom i les instal·lacions (necessiten xarxa),
# després la identitat (renova DHCP) i per últim la IP fixa.
for k in nom ssh mdns apagar rootssh rootvermell issue identitat ipfixa; do
    [[ -n ${SEL[$k]:-} ]] || continue
    echo
    "fer_$k"
done

# Resum
echo
echo "${C_B}================  RESUM  ================${C_0}"
for r in "${RESULTATS[@]}"; do
    estat=${r%%|*}; text=${r#*|}
    case $estat in
        OK)     echo "  ${C_V}✔${C_0} $text" ;;
        ERROR)  echo "  ${C_R}✘${C_0} $text" ;;
        *)      echo "  ${C_G}–${C_0} $text" ;;
    esac
done
[[ -d $BAK_DIR ]] && echo "  Còpies de seguretat: $BAK_DIR"
echo

if [[ -n ${SEL[nom]:-}${SEL[identitat]:-}${SEL[apagar]:-} ]]; then
    avis "Es recomana reiniciar perquè tots els canvis tinguin efecte."
    if [[ $INTERACTIU -eq 1 ]] && confirma "Vols reiniciar ara?"; then
        reboot
    fi
fi
