# shellcheck shell=bash
# ======================================================================
# Código común (src/comun.sh): build.sh lo incluye en cada script.
# ======================================================================

# ---------- Colores y mensajes ----------
if [ -t 1 ]; then
  VERDE='\033[0;32m'; AMARILLO='\033[1;33m'; ROJO='\033[0;31m'; NC='\033[0m'
else
  VERDE=''; AMARILLO=''; ROJO=''; NC=''
fi
info()  { echo -e "${VERDE}[INFO]${NC}  $*"; }
aviso() { echo -e "${AMARILLO}[AVISO]${NC} $*"; }
error() { echo -e "${ROJO}[ERROR]${NC} $*" >&2; }

trap 'error "Fallo en la línea $LINENO. Abortando."' ERR

SELLO=$(date +%Y%m%d-%H%M%S)

# Con "su" (sin guion) el PATH no incluye /usr/sbin ni /sbin, y faltarían usermod,
# update-grub, dhcpcd... Se añaden si no están.
for _dir in /usr/local/sbin /usr/sbin /sbin; do
  case ":$PATH:" in *":$_dir:"*) ;; *) PATH="$_dir:$PATH" ;; esac
done
unset _dir
export PATH

# ---------- Comprobaciones previas ----------
comprobar_root() {
  if [ "$(id -u)" -ne 0 ]; then
    error "Este script debe ejecutarse como root (usa sudo o su -)."
    exit 1
  fi
}

# ¿Hay una terminal para preguntar? Se usa /dev/tty porque, al ejecutar con
# "wget ... | bash", la entrada estándar es el propio script.
hay_tty() { { : </dev/tty; } 2>/dev/null; }

hay_systemd() { command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; }

# ---------- Registro de la ejecución ----------
# Desde que se llama, todo lo que se muestra se guarda también (sin colores) en
# /var/log/linux-script/. Se llama después de las preguntas para que el registro
# no desordene lo que se escribe en la terminal mientras se responde.
DIR_REGISTRO="/var/log/linux-script"
FICHERO_REGISTRO=""
iniciar_registro() {   # iniciar_registro NOMBRE_DEL_SCRIPT
  mkdir -p "$DIR_REGISTRO"
  chmod 700 "$DIR_REGISTRO"
  FICHERO_REGISTRO="$DIR_REGISTRO/$1-$SELLO.log"
  : > "$FICHERO_REGISTRO"
  chmod 600 "$FICHERO_REGISTRO"
  exec > >(tee >(sed -u 's/\x1b\[[0-9;]*m//g' >> "$FICHERO_REGISTRO")) 2>&1
  info "Registro de esta ejecución: $FICHERO_REGISTRO"
}

# ---------- Paquetes (apt) ----------
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a   # needrestart: reiniciar los servicios sin preguntar
APT_OPCIONES=(-y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)

actualizar_lista_paquetes() {
  info "Actualizando la lista de paquetes (apt update)..."
  apt-get update -y
}

# ¿Está instalado el paquete? ("dpkg -s" también da por bueno un paquete desinstalado
# del que solo quedan los ficheros de configuración)
paquete_instalado() {
  [ "$(dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null)" = installed ]
}

PAQUETES=()   # se rellena según lo elegido en el menú
instalar_paquetes() {
  [ "${#PAQUETES[@]}" -gt 0 ] || return 0
  info "Instalando: ${PAQUETES[*]}"
  apt-get "${APT_OPCIONES[@]}" install "${PAQUETES[@]}"
}

# ---------- Copias de seguridad ----------
copia_seguridad() {   # copia el fichero (si existe) a fichero.bak-FECHA y muestra la ruta
  local f="$1" copia="$1.bak-$SELLO"
  [ -e "$f" ] || return 0
  cp -aL "$f" "$copia"
  info "Copia de seguridad: $copia"
}

# ---------- SSH ----------
activar_ssh() {
  if ! paquete_instalado openssh-server; then
    aviso "openssh-server no está instalado; no se puede activar el servicio SSH."
    return 0
  fi
  if hay_systemd; then
    info "Activando el servicio SSH..."
    systemctl enable --now ssh
  else
    aviso "systemd no está activo; no se ha podido arrancar el servicio SSH."
  fi
}

# ---------- Nombre del equipo ----------
DOMINIO_LOCAL="home.arpa"
FICHERO_HOSTS="/etc/hosts"
FICHERO_HOSTNAME="/etc/hostname"
NOMBRE_EQUIPO=""

nombre_valido() {
  # RFC 1123: letras, números y guiones; 1-63 caracteres; sin guion al principio ni al final
  [[ "$1" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]]
}

preguntar_nombre_equipo() {
  local actual respuesta
  actual=$(hostname -s 2>/dev/null || cat "$FICHERO_HOSTNAME")

  if ! hay_tty; then
    NOMBRE_EQUIPO="$actual"
    aviso "Sin terminal interactiva: se mantiene el nombre del equipo '$NOMBRE_EQUIPO'."
    return
  fi

  while true; do
    printf '\n¿Nombre del equipo? [%s] (Intro para mantenerlo): ' "$actual" >/dev/tty
    IFS= read -r respuesta </dev/tty || respuesta=""
    respuesta="${respuesta:-$actual}"
    respuesta="${respuesta,,}"   # a minúsculas
    if nombre_valido "$respuesta"; then
      NOMBRE_EQUIPO="$respuesta"
      return
    fi
    error "Nombre no válido: usa solo letras, números y guiones (máx. 63, sin guion al principio ni al final)."
  done
}

configurar_nombre_equipo() {
  local fqdn="${NOMBRE_EQUIPO}.${DOMINIO_LOCAL}"
  local linea="127.0.1.1	${fqdn} ${NOMBRE_EQUIPO}"

  # /etc/hosts: sustituye la línea 127.0.1.1 (la que usan Debian y Ubuntu para el nombre del
  # equipo) y la coloca justo después de la de 127.0.0.1; si no existe ésta, la añade al final.
  info "Actualizando $FICHERO_HOSTS: $fqdn"
  touch "$FICHERO_HOSTS"
  awk -v linea="$linea" '
    $1 == "127.0.1.1" { next }
    { print }
    !hecho && $1 == "127.0.0.1" { print linea; hecho = 1 }
    END { if (!hecho) print linea }
  ' "$FICHERO_HOSTS" > "$FICHERO_HOSTS.tmp"
  cat "$FICHERO_HOSTS.tmp" > "$FICHERO_HOSTS"   # conserva permisos y propietario
  rm -f "$FICHERO_HOSTS.tmp"

  if [ "$(hostname -s 2>/dev/null)" = "$NOMBRE_EQUIPO" ]; then
    info "El nombre del equipo ya es '$NOMBRE_EQUIPO'."
    return
  fi

  info "Cambiando el nombre del equipo a '$NOMBRE_EQUIPO'..."
  if command -v hostnamectl >/dev/null 2>&1 && hay_systemd; then
    hostnamectl set-hostname "$NOMBRE_EQUIPO"
  else
    echo "$NOMBRE_EQUIPO" > "$FICHERO_HOSTNAME"
    hostname "$NOMBRE_EQUIPO"
  fi
}

# ---------- Prompt de root en rojo ----------
FICHERO_BASHRC_ROOT="/root/.bashrc"
prompt_root_rojo() {
  local bashrc="$FICHERO_BASHRC_ROOT"
  local inicio='# >>> linux-script: prompt root rojo >>>'
  local fin='# <<< linux-script: prompt root rojo <<<'

  info "Configurando el prompt de root en rojo..."
  touch "$bashrc"
  # Elimina un bloque anterior para no duplicarlo si el script se ejecuta varias veces
  sed -i "/^${inicio}\$/,/^${fin}\$/d" "$bashrc"

  cat >> "$bashrc" <<EOF
${inicio}
PS1='\${debian_chroot:+(\$debian_chroot)}\[\e[1;31m\]\u@\h\[\e[0m\]:\[\e[1;34m\]\w\[\e[1;31m\]\\\$\[\e[0m\] '
${fin}
EOF
}

# ---------- Reinicio ----------
reiniciar_equipo() {
  local i
  aviso "El equipo se reiniciará en 5 segundos (Ctrl+C para cancelar)..."
  for i in 5 4 3 2 1; do printf '%s ' "$i"; sleep 1; done
  echo
  if hay_systemd; then
    systemctl reboot
  else
    reboot
  fi
}

# ---------- Menús de selección ----------
# Cada script define sus listas de opciones (identificadores) y, en paralelo, si cada
# opción está marcada (1) o no (0), y las registra en LISTAS_MENU como "LISTA:SELECCION".
# También define descripcion(), que da el texto de cada identificador.
LISTAS_MENU=()

_buscar_opcion() {   # _buscar_opcion LISTA SELECCION ID [VALOR]: 0/1 = marcada o no, 2 = no está
  local -n _lista="$1" _sel="$2"
  local i
  for i in "${!_lista[@]}"; do
    if [ "${_lista[$i]}" = "$3" ]; then
      [ -n "${4:-}" ] && _sel[i]="$4"
      [ "${_sel[$i]}" = 1 ]
      return
    fi
  done
  return 2
}

seleccionada() {   # ¿está marcada la opción con este identificador (en cualquier menú)?
  local par r
  for par in "${LISTAS_MENU[@]}"; do
    _buscar_opcion "${par%%:*}" "${par#*:}" "$1" && r=0 || r=$?
    [ "$r" -ne 2 ] && return "$r"
  done
  return 1
}

marcar_opcion() {   # marcar_opcion ID 0|1
  local par
  for par in "${LISTAS_MENU[@]}"; do
    _buscar_opcion "${par%%:*}" "${par#*:}" "$1" "$2" || true
  done
}

# elegir_opciones "Título" LISTA SELECCION
elegir_opciones() {
  local titulo="$1" respuesta n i marca
  local -n lista="$2" sel="$3"
  hay_tty || return 0
  while true; do
    {
      echo
      echo "$titulo"
      for i in "${!lista[@]}"; do
        if [ "${sel[$i]}" = 1 ]; then marca="[x]"; else marca="[ ]"; fi
        printf '  %2d) %s %s\n' "$((i + 1))" "$marca" "$(descripcion "${lista[$i]}")"
      done
      echo
      echo "Escribe los números para marcar/desmarcar (p. ej.: 2 5), \"t\" = todos, \"n\" = ninguno,"
      echo "Intro = continuar, \"q\" = salir sin hacer nada."
      printf '> '
    } >/dev/tty
    IFS= read -r respuesta </dev/tty || respuesta=""
    case "$respuesta" in
      "")      return ;;
      q|Q)     info "Saliendo sin hacer cambios."; exit 0 ;;
      t|T)     for i in "${!sel[@]}"; do sel[i]=1; done ;;
      n|N)     for i in "${!sel[@]}"; do sel[i]=0; done ;;
      *)       for n in ${respuesta//,/ }; do
                 if [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -ge 1 ] && [ "$n" -le "${#lista[@]}" ]; then
                   i=$((n - 1)); sel[i]=$((1 - sel[i]))
                 else
                   error "Opción no válida: $n"
                 fi
               done ;;
    esac
  done
}

preguntar_continuar() {   # pregunta [S/n]; sale del script si la respuesta es no
  local respuesta
  printf '¿Continuar? [S/n]: ' >/dev/tty
  IFS= read -r respuesta </dev/tty || respuesta=""
  case "$respuesta" in
    ""|s|S|si|SI|sí|Sí|y|Y) return 0 ;;
    *) info "Cancelado. No se ha hecho ningún cambio."; exit 0 ;;
  esac
}

# Ejecuta la función $2 si la opción $1 está marcada. Se usa "if" y no "&&"
# para que "set -e" siga deteniendo el script si la función falla.
si_marcada() {
  if seleccionada "$1"; then "$2"; fi
}
