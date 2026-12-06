#!/usr/bin/env bash
#
# install.sh — Configuración inicial de Debian (openssh-server, curl, sudo, git,
#              nombre del equipo, usuario en sudo, red, DNS, GRUB, IP en /etc/issue
#              y prompt de root en rojo)
#
# Ejecución en una línea:
#   su -
#   wget -qO- https://github.com/surikata3k/linux-script/releases/latest/download/install.sh | bash
#
# o, si ya hay sudo y curl:
#   curl -fsSL https://github.com/surikata3k/linux-script/releases/latest/download/install.sh | sudo bash
#
set -Eeuo pipefail

# @incluir comun.sh

comprobar_debian() {
  if [ ! -f /etc/debian_version ]; then
    error "Este script solo está pensado para Debian o derivadas."
    exit 1
  fi
  # shellcheck disable=SC1091
  . /etc/os-release
  info "Sistema detectado: ${PRETTY_NAME:-Debian $(cat /etc/debian_version)}"
}

# ---------- Usuario en el grupo sudo ----------
# Primer usuario real (que existe en el sistema) con carpeta en /home
primer_usuario_home() {
  local dir usuario
  for dir in /home/*/; do
    [ -d "$dir" ] || continue
    usuario=$(basename "$dir")
    if getent passwd "$usuario" >/dev/null; then
      echo "$usuario"
      return
    fi
  done
}

# Pregunta qué usuario añadir a sudo
USUARIO_SUDO=""
preguntar_usuario_sudo() {
  local propuesto respuesta
  propuesto=$(primer_usuario_home)

  if ! hay_tty; then
    # Dar permisos de administrador sin preguntar sería peligroso
    USUARIO_SUDO=""
    aviso "Sin terminal interactiva: no se añade ningún usuario a sudo."
    return
  fi

  while true; do
    if [ -n "$propuesto" ]; then
      printf '¿Qué usuario quieres añadir a sudo? [%s] (escribe "-" para ninguno): ' "$propuesto" >/dev/tty
    else
      printf '¿Qué usuario quieres añadir a sudo? (Intro para ninguno): ' >/dev/tty
    fi
    IFS= read -r respuesta </dev/tty || respuesta=""
    respuesta="${respuesta:-$propuesto}"

    if [ -z "$respuesta" ] || [ "$respuesta" = "-" ]; then
      USUARIO_SUDO=""
      aviso "No se añadirá ningún usuario a sudo."
      return
    fi
    if getent passwd "$respuesta" >/dev/null; then
      USUARIO_SUDO="$respuesta"
      return
    fi
    error "El usuario '$respuesta' no existe. Inténtalo de nuevo."
  done
}

anadir_usuario_sudo() {
  [ -n "$USUARIO_SUDO" ] || return 0
  if ! getent group sudo >/dev/null; then
    aviso "El grupo sudo no existe; no se puede añadir '$USUARIO_SUDO'."
    return 0
  fi
  if ! command -v sudo >/dev/null 2>&1; then
    aviso "El paquete sudo no está instalado: '$USUARIO_SUDO' estará en el grupo, pero no podrá usar sudo hasta instalarlo."
  fi
  if id -nG "$USUARIO_SUDO" | tr ' ' '\n' | grep -qx sudo; then
    info "El usuario '$USUARIO_SUDO' ya está en el grupo sudo."
  else
    info "Añadiendo '$USUARIO_SUDO' al grupo sudo..."
    usermod -aG sudo "$USUARIO_SUDO"
    aviso "'$USUARIO_SUDO' tendrá permisos de sudo a partir de su próximo inicio de sesión."
  fi
}

# ---------- Utilidades de red ----------
ip_valida() {   # IPv4 a.b.c.d con cada número entre 0 y 255
  local IFS=. o
  [[ "$1" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || return 1
  for o in $1; do [ "$o" -le 255 ] || return 1; done
}

ip_cidr_valida() {   # a.b.c.d/prefijo
  [[ "$1" == */* ]] || return 1
  local p="${1#*/}"
  ip_valida "${1%/*}" && [[ "$p" =~ ^[0-9]{1,2}$ ]] && [ "$p" -ge 1 ] && [ "$p" -le 32 ]
}

mascara_a_prefijo() {   # 255.255.255.0 -> 24
  local IFS=. o n=0 b
  for o in $1; do
    for b in 128 64 32 16 8 4 2 1; do
      [ $((o & b)) -ne 0 ] && n=$((n + 1))
    done
  done
  echo "$n"
}

# ---------- Desactivar el DNS del DHCP (dhcpcd) ----------
FICHERO_DHCPCD="/etc/dhcpcd.conf"
desactivar_dns_dhcp() {
  info "Desactivando el DNS del DHCP en $FICHERO_DHCPCD (nohook resolv.conf)..."
  if [ -f "$FICHERO_DHCPCD" ] && grep -qE '^[[:space:]]*nohook[[:space:]].*resolv\.conf' "$FICHERO_DHCPCD"; then
    info "$FICHERO_DHCPCD ya contiene 'nohook resolv.conf'."
  else
    copia_seguridad "$FICHERO_DHCPCD"
    printf '\n# linux-script: no sobrescribir /etc/resolv.conf con los DNS del DHCP\nnohook resolv.conf\n' >> "$FICHERO_DHCPCD"
  fi
  if ! command -v dhcpcd >/dev/null 2>&1; then
    aviso "dhcpcd no está instalado: esta opción solo tiene efecto si el cliente DHCP es dhcpcd."
  fi
}

# ---------- DNS en /etc/resolv.conf ----------
FICHERO_RESOLV="/etc/resolv.conf"
DNS_POR_DEFECTO="1.1.1.1"
DNS_SERVIDORES=()

dns_actuales() {
  [ -f "$FICHERO_RESOLV" ] && awk '$1 == "nameserver" { printf "%s%s", s, $2; s = " " }' "$FICHERO_RESOLV" || true
}

preguntar_dns() {
  local respuesta d ok
  if ! hay_tty; then
    # Cambiar el DNS sin preguntar podría romper la resolución de nombres de la red local
    DNS_SERVIDORES=()
    aviso "Sin terminal interactiva: no se modifican los servidores DNS."
    return
  fi
  printf 'Servidores DNS actuales: %s\n' "$(dns_actuales)" >/dev/tty
  while true; do
    printf 'Servidores DNS separados por espacios [%s]: ' "$DNS_POR_DEFECTO" >/dev/tty
    IFS= read -r respuesta </dev/tty || respuesta=""
    respuesta="${respuesta:-$DNS_POR_DEFECTO}"
    read -r -a DNS_SERVIDORES <<< "${respuesta//,/ }"
    [ "${#DNS_SERVIDORES[@]}" -gt 0 ] || { error "Indica al menos un servidor DNS."; continue; }
    ok=1
    for d in "${DNS_SERVIDORES[@]}"; do
      ip_valida "$d" || { error "Dirección IPv4 no válida: $d"; ok=0; }
    done
    if [ "${#DNS_SERVIDORES[@]}" -gt 3 ]; then
      aviso "Linux solo usa los 3 primeros servidores DNS."
    fi
    [ "$ok" = 1 ] && return
  done
}

configurar_dns() {
  local d otras
  [ "${#DNS_SERVIDORES[@]}" -gt 0 ] || return 0
  info "Configurando $FICHERO_RESOLV: ${DNS_SERVIDORES[*]}"
  copia_seguridad "$FICHERO_RESOLV"
  # Se conservan las líneas search/domain/options que hubiera
  otras=$( [ -f "$FICHERO_RESOLV" ] && grep -E '^[[:space:]]*(search|domain|options)[[:space:]]' "$FICHERO_RESOLV" || true)
  if [ -L "$FICHERO_RESOLV" ]; then
    aviso "$FICHERO_RESOLV era un enlace a $(readlink "$FICHERO_RESOLV"); se sustituye por un fichero normal."
    rm -f "$FICHERO_RESOLV"
  fi
  {
    echo "# Generado por linux-script ($SELLO)"
    [ -n "$otras" ] && echo "$otras"
    for d in "${DNS_SERVIDORES[@]}"; do echo "nameserver $d"; done
  } > "$FICHERO_RESOLV"
}

# ---------- Interfaces de red IPv4 (ifupdown: /etc/network/interfaces) ----------
FICHERO_INTERFACES="/etc/network/interfaces"
DIR_SYS_NET="/sys/class/net"
INTERFACES=()
declare -gA RED_METODO=() RED_IP=() RED_GW=()   # metodo: dhcp | static | off

listar_interfaces() {   # interfaces físicas (con dispositivo); si no hay, todas menos lo
  local d n fisicas=() todas=()
  for d in "$DIR_SYS_NET"/*; do
    n=$(basename "$d")
    [ "$n" = lo ] && continue
    todas+=("$n")
    [ -e "$d/device" ] && fisicas+=("$n")
  done
  if [ "${#fisicas[@]}" -gt 0 ]; then printf '%s\n' "${fisicas[@]}"
  elif [ "${#todas[@]}" -gt 0 ]; then printf '%s\n' "${todas[@]}"; fi
}

# Lee la configuración IPv4 actual de una interfaz: "metodo ip/prefijo puerta"
config_actual_interfaz() {
  [ -f "$FICHERO_INTERFACES" ] || { echo "off - -"; return; }
  awk -v ifc="$1" '
    $1 == "iface" { dentro = 0; if ($2 == ifc && $3 == "inet") { dentro = 1; metodo = $4 }; next }
    $1 ~ /^(auto|allow-|source|mapping)/ { dentro = 0; next }
    dentro && $1 == "address" { ip = $2 }
    dentro && $1 == "netmask" { mascara = $2 }
    dentro && $1 == "gateway" { gw = $2 }
    END {
      if (metodo == "") metodo = "off"
      print metodo, (ip == "" ? "-" : ip), (gw == "" ? "-" : gw), (mascara == "" ? "-" : mascara)
    }
  ' "$FICHERO_INTERFACES"
}

preguntar_red() {
  local ifc metodo ip gw mascara def respuesta
  if ! hay_tty; then
    aviso "Sin terminal interactiva: no se modifica la configuración de red."
    return
  fi
  if ! paquete_instalado ifupdown; then
    aviso "ifupdown no está instalado: este sistema gestiona la red con otro programa"
    aviso "(NetworkManager, netplan...). No se modifica la configuración de red."
    return
  fi
  if hay_systemd && systemctl is-active --quiet NetworkManager 2>/dev/null; then
    aviso "NetworkManager está activo: las interfaces que configures aquí dejarán de gestionarse con él."
  fi
  mapfile -t INTERFACES < <(listar_interfaces)
  if [ "${#INTERFACES[@]}" -eq 0 ]; then
    aviso "No se han encontrado interfaces de red."
    return
  fi
  for ifc in "${INTERFACES[@]}"; do
    read -r metodo ip gw mascara <<< "$(config_actual_interfaz "$ifc")"
    [ "$ip" != "-" ] && [[ "$ip" != */* ]] && [ "$mascara" != "-" ] && ip="$ip/$(mascara_a_prefijo "$mascara")"
    [ "$ip" = "-" ] && ip=""
    [ "$gw" = "-" ] && gw=""
    case "$metodo" in
      static) def=m ;;
      off|manual) def=x ;;
      *) def=d ;;
    esac

    while true; do
      printf '\nInterfaz %s (actual: %s%s)\n' "$ifc" "$metodo" "${ip:+ $ip}" >/dev/tty
      printf '  [d] DHCP, [m] manual (IP fija), [x] desactivar [%s]: ' "$def" >/dev/tty
      IFS= read -r respuesta </dev/tty || respuesta=""
      respuesta="${respuesta:-$def}"
      case "${respuesta,,}" in
        d|m|x) def="${respuesta,,}"; break ;;
        *) error "Opción no válida: $respuesta" ;;
      esac
    done
    if [ "$def" = m ]; then
      while true; do
        printf '  IP/prefijo (p. ej. 192.168.1.10/24)%s: ' "${ip:+ [$ip]}" >/dev/tty
        IFS= read -r respuesta </dev/tty || respuesta=""
        respuesta="${respuesta:-$ip}"
        ip_cidr_valida "$respuesta" && { ip="$respuesta"; break; }
        error "Formato no válido. Usa IP/prefijo, por ejemplo 192.168.1.10/24."
      done
      while true; do
        printf '  Puerta de enlace (Intro = %s, "-" = ninguna): ' "${gw:-ninguna}" >/dev/tty
        IFS= read -r respuesta </dev/tty || respuesta=""
        respuesta="${respuesta:-${gw:--}}"
        [ "$respuesta" = "-" ] && { gw=""; break; }
        ip_valida "$respuesta" && { gw="$respuesta"; break; }
        error "Dirección IPv4 no válida: $respuesta"
      done
    fi

    case "$def" in
      d) RED_METODO[$ifc]=dhcp ;;
      m) RED_METODO[$ifc]=static; RED_IP[$ifc]="$ip"; RED_GW[$ifc]="$gw" ;;
      x) RED_METODO[$ifc]=off ;;
    esac
  done
}

interfaz_ruta_defecto() {   # interfaz por la que sale ahora la ruta por defecto (puede estar vacía)
  command -v ip >/dev/null 2>&1 || return 0
  ip -4 route show default 2>/dev/null \
    | awk '{ for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit } }'
}

avisos_red() {   # avisos para el resumen si la configuración elegida puede dejar el equipo sin red
  local ifc configuradas=0 defecto
  for ifc in "${INTERFACES[@]}"; do
    [ "${RED_METODO[$ifc]}" != off ] && configuradas=$((configuradas + 1))
  done
  if [ "$configuradas" -eq 0 ]; then
    echo "  ! Aviso: ninguna interfaz quedará configurada: el equipo no tendrá red al reiniciar."
  fi
  defecto=$(interfaz_ruta_defecto)
  if [ -n "$defecto" ] && [ "${RED_METODO[$defecto]:-}" = off ]; then
    echo "  ! Aviso: desactivas $defecto, que es la interfaz por la que ahora sale a Internet"
    echo "    (y probablemente la de tu conexión SSH)."
  fi
}

resumen_red() {
  local ifc
  for ifc in "${INTERFACES[@]}"; do
    case "${RED_METODO[$ifc]}" in
      dhcp)   echo "      $ifc: DHCP" ;;
      static) echo "      $ifc: manual ${RED_IP[$ifc]}${RED_GW[$ifc]:+, puerta de enlace ${RED_GW[$ifc]}}" ;;
      off)    echo "      $ifc: desactivada" ;;
    esac
  done
}

# Escribe las estrofas del fichero actual que no gestiona el script, para conservarlas:
# las de otras interfaces (puentes, VLAN...), las IPv6 ("inet6"), "mapping" y otros "source".
# Se quitan las IPv4 ("inet") de las interfaces que se configuran, "lo" y la cabecera.
estrofas_conservadas() {
  [ -f "$FICHERO_INTERFACES" ] || return 0
  GESTIONADAS="lo ${INTERFACES[*]}" awk '
    BEGIN { n = split(ENVIRON["GESTIONADAS"], g, " "); for (i = 1; i <= n; i++) gest[g[i]] = 1 }
    function nueva(conservar) { mantener = conservar; dentro = 1 }
    $1 == "iface" { nueva(!(($2 in gest) && ($3 == "inet" || $2 == "lo"))); if (mantener) print; next }
    $1 == "auto" || $1 ~ /^allow-/ {
      linea = $1
      for (i = 2; i <= NF; i++) if (!($i in gest)) linea = linea " " $i
      nueva(linea != $1); if (mantener) print linea; next
    }
    $1 == "mapping" { nueva(1); print; next }
    $1 ~ /^source/ { nueva($2 !~ /interfaces\.d\/\*$/); if (mantener) print; next }
    !dentro { next }                   # comentarios de la cabecera
    /^[[:space:]]*$/ { next }
    mantener { print }
  ' "$FICHERO_INTERFACES"
}

configurar_red() {
  local ifc dir conservadas
  [ "${#INTERFACES[@]}" -gt 0 ] || return 0
  info "Escribiendo $FICHERO_INTERFACES..."
  conservadas=$(estrofas_conservadas)
  copia_seguridad "$FICHERO_INTERFACES"
  dir=$(dirname "$FICHERO_INTERFACES")
  mkdir -p "$dir"
  {
    echo "# Generado por linux-script ($SELLO)"
    echo
    if [ -d "$dir/interfaces.d" ]; then echo "source $dir/interfaces.d/*"; echo; fi
    echo "auto lo"
    echo "iface lo inet loopback"
    for ifc in "${INTERFACES[@]}"; do
      echo
      case "${RED_METODO[$ifc]}" in
        dhcp)
          echo "# $ifc: DHCP"
          echo "allow-hotplug $ifc"
          echo "iface $ifc inet dhcp" ;;
        static)
          echo "# $ifc: IP fija"
          echo "auto $ifc"
          echo "iface $ifc inet static"
          echo "    address ${RED_IP[$ifc]}"
          if [ -n "${RED_GW[$ifc]}" ]; then echo "    gateway ${RED_GW[$ifc]}"; fi ;;
        off)
          echo "# $ifc: desactivada (sin configuración)" ;;
      esac
    done
    if [ -n "$conservadas" ]; then
      echo
      echo "# Conservado del fichero anterior (otras interfaces, IPv6...)"
      echo "$conservadas"
    fi
  } > "$FICHERO_INTERFACES"
  aviso "La nueva configuración de red se aplicará al reiniciar el equipo."
}

# ¿Alguna interfaz usa DHCP (según lo elegido o, si no se configura la red, el fichero actual)?
hay_dhcp() {
  local ifc
  if seleccionada red && [ "${#INTERFACES[@]}" -gt 0 ]; then
    for ifc in "${INTERFACES[@]}"; do [ "${RED_METODO[$ifc]}" = dhcp ] && return 0; done
    return 1
  fi
  [ -f "$FICHERO_INTERFACES" ] && grep -qE '^[[:space:]]*iface[[:space:]].*inet[[:space:]]+dhcp' "$FICHERO_INTERFACES"
}

# ---------- GRUB ----------
FICHERO_GRUB="/etc/default/grub"
GRUB_TIMEOUT_NUEVO=0
configurar_grub() {
  if [ ! -f "$FICHERO_GRUB" ]; then
    aviso "No existe $FICHERO_GRUB; no se modifica GRUB."
    return 0
  fi
  info "Poniendo GRUB_TIMEOUT=$GRUB_TIMEOUT_NUEVO en $FICHERO_GRUB..."
  copia_seguridad "$FICHERO_GRUB"
  if grep -qE '^[[:space:]]*GRUB_TIMEOUT=' "$FICHERO_GRUB"; then
    sed -i -E "s/^[[:space:]]*GRUB_TIMEOUT=.*/GRUB_TIMEOUT=$GRUB_TIMEOUT_NUEVO/" "$FICHERO_GRUB"
  else
    echo "GRUB_TIMEOUT=$GRUB_TIMEOUT_NUEVO" >> "$FICHERO_GRUB"
  fi
  if command -v update-grub >/dev/null 2>&1; then
    info "Ejecutando update-grub..."
    update-grub
  else
    aviso "update-grub no está disponible; ejecútalo cuando GRUB esté instalado."
  fi
}

# ---------- IP en la pantalla de login (/etc/issue) ----------
FICHERO_ISSUE="/etc/issue"
LINEA_ISSUE='IP: \4'   # getty sustituye \4 por la dirección IPv4 del equipo
ip_en_issue() {
  if [ -f "$FICHERO_ISSUE" ] && grep -qxF "$LINEA_ISSUE" "$FICHERO_ISSUE"; then
    info "$FICHERO_ISSUE ya contiene '$LINEA_ISSUE'."
    return 0
  fi
  info "Añadiendo '$LINEA_ISSUE' a $FICHERO_ISSUE..."
  copia_seguridad "$FICHERO_ISSUE"
  touch "$FICHERO_ISSUE"
  # Se añade tras el texto existente (quitando las líneas vacías del final) y se deja
  # una línea en blanco antes del "login:", como en el fichero original de Debian.
  # (la línea se pasa por el entorno: "awk -v" convertiría \4 en un carácter de control)
  LINEA="$LINEA_ISSUE" awk '
    /^[[:space:]]*$/ { vacias++; next }
    { while (vacias > 0) { print ""; vacias-- }; print }
    END { print ENVIRON["LINEA"]; print "" }
  ' "$FICHERO_ISSUE" > "$FICHERO_ISSUE.tmp"
  cat "$FICHERO_ISSUE.tmp" > "$FICHERO_ISSUE"
  rm -f "$FICHERO_ISSUE.tmp"
}

# ---------- Menú de selección ----------
# Un paquete de apt se añade como "pkg:nombre".
TAREAS=(nombre pkg:openssh-server pkg:curl pkg:sudo pkg:git ssh usuario_sudo red dns_dhcp dns grub issue prompt reiniciar)
SELECCION=(1   1                  1        1        1       1   1            1   1        1   1    1     1      0)
# "reiniciar" va siempre al final y no está marcado por defecto.
LISTAS_MENU=("TAREAS:SELECCION")

descripcion() {
  case "$1" in
    nombre)       echo "Cambiar el nombre del equipo y añadirlo a /etc/hosts como nombre.${DOMINIO_LOCAL}" ;;
    pkg:*)        local p="${1#pkg:}"
                  if paquete_instalado "$p"; then echo "Instalar $p (ya instalado)"
                  else echo "Instalar $p"; fi ;;
    ssh)          echo "Activar y arrancar el servicio SSH" ;;
    usuario_sudo) echo "Añadir un usuario al grupo sudo" ;;
    red)          echo "Configurar las interfaces de red IPv4 (DHCP, manual o desactivada)" ;;
    dns_dhcp)     echo "Desactivar el DNS del DHCP (nohook resolv.conf en $FICHERO_DHCPCD)" ;;
    dns)          echo "Configurar los servidores DNS de $FICHERO_RESOLV (por defecto $DNS_POR_DEFECTO)" ;;
    issue)        echo "Mostrar la IP en la pantalla de login (añadir '$LINEA_ISSUE' a $FICHERO_ISSUE)" ;;
    grub)         local t; t=$( [ -f "$FICHERO_GRUB" ] && sed -n -E 's/^[[:space:]]*GRUB_TIMEOUT=//p' "$FICHERO_GRUB" | tail -1 )
                  echo "Poner GRUB_TIMEOUT=$GRUB_TIMEOUT_NUEVO en $FICHERO_GRUB (actual: ${t:-?}) y ejecutar update-grub" ;;
    prompt)       echo "Poner el prompt de root en rojo" ;;
    reiniciar)    echo "Reiniciar el equipo al terminar" ;;
  esac
}

confirmar() {
  hay_tty || return 0
  {
    echo
    echo "Se va a aplicar:"
    seleccionada nombre       && echo "  - Nombre del equipo: $NOMBRE_EQUIPO ($NOMBRE_EQUIPO.$DOMINIO_LOCAL en $FICHERO_HOSTS)"
    [ "${#PAQUETES[@]}" -gt 0 ] && echo "  - Instalar: ${PAQUETES[*]}"
    seleccionada ssh          && echo "  - Activar y arrancar el servicio SSH"
    seleccionada usuario_sudo && [ -n "$USUARIO_SUDO" ] && echo "  - Añadir '$USUARIO_SUDO' al grupo sudo"
    if seleccionada red && [ "${#INTERFACES[@]}" -gt 0 ]; then
      echo "  - Red IPv4 ($FICHERO_INTERFACES, se aplica al reiniciar):"
      resumen_red
      avisos_red
    fi
    seleccionada dns_dhcp     && echo "  - Añadir 'nohook resolv.conf' a $FICHERO_DHCPCD"
    seleccionada dns          && echo "  - DNS en $FICHERO_RESOLV: ${DNS_SERVIDORES[*]}"
    seleccionada grub         && echo "  - GRUB_TIMEOUT=$GRUB_TIMEOUT_NUEVO y update-grub"
    seleccionada issue        && echo "  - Añadir '$LINEA_ISSUE' a $FICHERO_ISSUE"
    seleccionada prompt       && echo "  - Prompt de root en rojo"
    seleccionada reiniciar    && echo "  - Reiniciar el equipo al terminar"
    if seleccionada dns && ! seleccionada dns_dhcp && hay_dhcp; then
      echo "  ! Aviso: alguna interfaz usa DHCP y no has marcado desactivar su DNS:"
      echo "    el cliente DHCP podría sobrescribir $FICHERO_RESOLV."
    fi
  } >/dev/tty
  preguntar_continuar
}

principal() {
  local t
  if hay_tty; then
    elegir_opciones "Cambios que puede hacer el script:" TAREAS SELECCION
  else
    aviso "Sin terminal interactiva: se aplicarán los cambios marcados por defecto, salvo la red,"
    aviso "los servidores DNS y el usuario de sudo, que necesitan respuesta."
  fi

  PAQUETES=()
  for t in "${TAREAS[@]}"; do
    [[ "$t" == pkg:* ]] && seleccionada "$t" && PAQUETES+=("${t#pkg:}")
  done
  if [[ " ${SELECCION[*]} " != *" 1 "* ]]; then
    info "No has seleccionado ningún cambio."
    exit 0
  fi

  # Las preguntas van antes de instalar para no tener que esperar a que acabe apt
  si_marcada nombre       preguntar_nombre_equipo
  si_marcada usuario_sudo preguntar_usuario_sudo
  si_marcada red          preguntar_red
  si_marcada dns          preguntar_dns
  confirmar

  iniciar_registro install
  si_marcada nombre       configurar_nombre_equipo
  instalar_paquetes
  si_marcada usuario_sudo anadir_usuario_sudo
  si_marcada ssh          activar_ssh
  si_marcada dns_dhcp     desactivar_dns_dhcp
  si_marcada dns          configurar_dns
  si_marcada red          configurar_red   # al final: no se aplica hasta reiniciar
  si_marcada grub         configurar_grub
  si_marcada issue        ip_en_issue
  si_marcada prompt       prompt_root_rojo
  return 0
}

main() {
  comprobar_root
  comprobar_debian
  actualizar_lista_paquetes
  principal
  info "¡Terminado!"
  if seleccionada reiniciar; then
    reiniciar_equipo
  else
    if seleccionada prompt; then
      info "Abre una nueva sesión de root (o ejecuta: source /root/.bashrc) para ver el prompt rojo."
    fi
    if seleccionada red && [ "${#INTERFACES[@]}" -gt 0 ]; then
      aviso "Reinicia el equipo para aplicar la nueva configuración de red."
    fi
  fi
}

# Las pruebas (tests/) cargan las funciones con LINUX_SCRIPT_TEST=1 sin ejecutar nada
[ "${LINUX_SCRIPT_TEST:-}" = 1 ] || main "$@"
