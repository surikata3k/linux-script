#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154,SC2329  # las pruebas fijan variables y sustituyen comandos que usan los scripts cargados
# Pruebas de las funciones propias de install.sh (Debian).
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
cargar install.sh

echo "-- Direcciones IPv4"
cierto "ip válida 192.168.1.10"        ip_valida 192.168.1.10
falso  "ip no válida 256.1.1.1"        ip_valida 256.1.1.1
falso  "ip no válida 1.2.3"            ip_valida 1.2.3
cierto "ip/prefijo válida 10.0.0.5/24" ip_cidr_valida 10.0.0.5/24
falso  "prefijo /33 no válido"         ip_cidr_valida 10.0.0.5/33
falso  "sin prefijo no válido"         ip_cidr_valida 10.0.0.5
igual  "255.255.255.0 -> 24"   "$(mascara_a_prefijo 255.255.255.0)" 24
igual  "255.255.240.0 -> 20"   "$(mascara_a_prefijo 255.255.240.0)" 20

echo "-- /etc/issue"
FICHERO_ISSUE="$TMP_PRUEBA/issue"
printf 'Debian GNU/Linux 13 \\n \\l\n\n' > "$FICHERO_ISSUE"
ip_en_issue >/dev/null
ip_en_issue >/dev/null   # dos veces: no debe duplicarla
igual "añade 'IP: \\4' una sola vez" "$(cat "$FICHERO_ISSUE")" "$(printf 'Debian GNU/Linux 13 \\n \\l\nIP: \\4\n')"

echo "-- /etc/network/interfaces"
FICHERO_INTERFACES="$TMP_PRUEBA/interfaces"
cat > "$FICHERO_INTERFACES" <<'EOF'
auto lo
iface lo inet loopback
auto ens18
iface ens18 inet static
    address 192.168.1.10
    netmask 255.255.255.0
    gateway 192.168.1.1
EOF
igual "lee la configuración actual" "$(config_actual_interfaz ens18)" "static 192.168.1.10 192.168.1.1 255.255.255.0"
igual "interfaz sin configurar" "$(config_actual_interfaz ens19)" "off - - -"

INTERFACES=(ens18 ens19)
RED_METODO=([ens18]=static [ens19]=dhcp)
RED_IP=([ens18]=10.0.0.5/24)
RED_GW=([ens18]=10.0.0.1)
configurar_red >/dev/null
contiene "escribe la IP fija"         "$(cat "$FICHERO_INTERFACES")" "iface ens18 inet static"
contiene "escribe la puerta de enlace" "$(cat "$FICHERO_INTERFACES")" "gateway 10.0.0.1"
contiene "escribe el DHCP"            "$(cat "$FICHERO_INTERFACES")" "iface ens19 inet dhcp"
cierto "guarda una copia del fichero anterior" test -f "$FICHERO_INTERFACES.bak-$SELLO"

echo "-- /etc/network/interfaces: conserva lo que no gestiona"
cat > "$FICHERO_INTERFACES" <<'EOF'
# Cabecera de Debian
source /etc/network/interfaces.d/*

auto lo br0
iface lo inet loopback

allow-hotplug ens18
iface ens18 inet static
    address 192.168.1.10/24
iface ens18 inet6 auto

iface br0 inet static
    bridge_ports ens19
    address 10.1.1.1/24
EOF
INTERFACES=(ens18)
RED_METODO=([ens18]=dhcp)
configurar_red >/dev/null
red=$(cat "$FICHERO_INTERFACES")
contiene    "configura ens18 por DHCP"         "$red" "iface ens18 inet dhcp"
no_contiene "quita la IPv4 anterior de ens18"  "$red" "192.168.1.10"
contiene    "conserva la IPv6 de ens18"        "$red" "iface ens18 inet6 auto"
contiene    "conserva el puente br0"           "$red" "$(printf 'iface br0 inet static\n    bridge_ports ens19')"
contiene    "conserva auto br0 (sin lo)"       "$red" "$(printf 'auto br0\n')"
igual       "una sola línea iface lo"          "$(grep -c '^iface lo' <<< "$red")" 1
no_contiene "quita la cabecera anterior"       "$red" "Cabecera de Debian"

echo "-- Avisos de red"
interfaz_ruta_defecto() { echo ens18; }
INTERFACES=(ens18 ens19)
RED_METODO=([ens18]=off [ens19]=off)
contiene "avisa si no queda ninguna interfaz" "$(avisos_red)" "ninguna interfaz"
contiene "avisa si se desactiva la de salida" "$(avisos_red)" "desactivas ens18"
RED_METODO=([ens18]=dhcp [ens19]=off)
igual    "sin avisos si la de salida sigue"   "$(avisos_red)" ""

echo "-- Sin terminal: no toca DNS ni sudo"
hay_tty() { return 1; }
preguntar_dns 2>/dev/null >/dev/null
igual "sin DNS" "${#DNS_SERVIDORES[@]}" 0
preguntar_usuario_sudo >/dev/null 2>&1
igual "sin usuario de sudo" "$USUARIO_SUDO" ""
unset -f hay_tty

echo "-- DNS"
FICHERO_RESOLV="$TMP_PRUEBA/resolv.conf"
printf 'search home.arpa\nnameserver 8.8.8.8\n' > "$FICHERO_RESOLV"
DNS_SERVIDORES=(1.1.1.1 9.9.9.9)
configurar_dns >/dev/null
contiene "conserva search" "$(cat "$FICHERO_RESOLV")" "search home.arpa"
contiene "pone los DNS nuevos" "$(cat "$FICHERO_RESOLV")" "$(printf 'nameserver 1.1.1.1\nnameserver 9.9.9.9')"
no_contiene "quita los DNS viejos" "$(cat "$FICHERO_RESOLV")" "8.8.8.8"

terminar
