#!/usr/bin/env bash
#
# ubuntu-desktop.sh — Configuración inicial de Ubuntu Desktop recién instalado
#                     (actualización, paquetes, VS Code, Brave, SSH, cortafuegos, Flatpak,
#                     ajustes de GNOME, nombre del equipo y prompt de root en rojo)
#
# Ejecución en una línea:
#   curl -fsSL https://raw.githubusercontent.com/surikata3k/linux-script/main/ubuntu-desktop.sh | sudo bash
#
# o con wget (viene instalado por defecto en Ubuntu):
#   wget -qO- https://raw.githubusercontent.com/surikata3k/linux-script/main/ubuntu-desktop.sh | sudo bash
#
set -Eeuo pipefail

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

# ---------- Comprobaciones previas ----------
comprobar_root() {
  if [ "$(id -u)" -ne 0 ]; then
    error "Este script debe ejecutarse como root (usa sudo)."
    exit 1
  fi
}

comprobar_ubuntu() {
  # shellcheck disable=SC1091
  [ -f /etc/os-release ] && . /etc/os-release
  if [ "${ID:-}" != ubuntu ] && [[ " ${ID_LIKE:-} " != *" ubuntu "* ]]; then
    error "Este script solo está pensado para Ubuntu o derivadas (para Debian usa install.sh)."
    exit 1
  fi
  info "Sistema detectado: ${PRETTY_NAME:-Ubuntu}"
  if ! command -v gnome-shell >/dev/null 2>&1; then
    aviso "No se ha encontrado GNOME: los ajustes del escritorio no tendrán efecto."
  fi
}

# ¿Hay una terminal para preguntar? Se usa /dev/tty porque, al ejecutar con
# "curl ... | sudo bash", la entrada estándar es el propio script.
hay_tty() { { : </dev/tty; } 2>/dev/null; }

hay_systemd() { command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; }

# ---------- Paquetes ----------
export DEBIAN_FRONTEND=noninteractive
APT_OPCIONES=(-y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)

actualizar_lista_paquetes() {
  info "Actualizando la lista de paquetes (apt update)..."
  apt-get update -y
}

actualizar_sistema() {
  info "Actualizando el sistema (apt full-upgrade)..."
  apt-get "${APT_OPCIONES[@]}" full-upgrade
  apt-get -y autoremove
}

PAQUETES=()   # se rellena según lo elegido en el menú
instalar_paquetes() {
  [ "${#PAQUETES[@]}" -gt 0 ] || return 0
  info "Instalando: ${PAQUETES[*]}"
  apt-get "${APT_OPCIONES[@]}" install "${PAQUETES[@]}"
}

# ---------- SSH ----------
activar_ssh() {
  if ! dpkg -s openssh-server >/dev/null 2>&1; then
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

# ---------- Cortafuegos (ufw) ----------
configurar_cortafuegos() {
  if ! command -v ufw >/dev/null 2>&1; then
    info "Instalando ufw..."
    apt-get "${APT_OPCIONES[@]}" install ufw
  fi
  if dpkg -s openssh-server >/dev/null 2>&1; then
    info "Permitiendo SSH en el cortafuegos..."
    ufw allow OpenSSH >/dev/null || ufw allow 22/tcp
  fi
  info "Activando el cortafuegos (ufw): se bloquean las conexiones entrantes no permitidas..."
  if ! ufw --force enable; then
    aviso "No se ha podido activar ufw (¿falta soporte de iptables/nftables en el kernel?)."
  fi
}

# ---------- Flatpak + Flathub ----------
configurar_flatpak() {
  info "Instalando Flatpak y añadiendo el repositorio Flathub..."
  apt-get "${APT_OPCIONES[@]}" install flatpak
  flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
  aviso "Las aplicaciones de Flathub aparecerán en el menú tras cerrar e iniciar sesión."
}

# ---------- Aplicaciones de repositorios oficiales externos ----------
# Se añade el repositorio apt del fabricante para que se actualicen con apt.
DIR_KEYRINGS="/usr/share/keyrings"
DIR_FUENTES="/etc/apt/sources.list.d"
PAQUETES_EXTERNOS=()   # se rellena con los paquetes de los repositorios añadidos

descargar() {   # descargar URL FICHERO (Ubuntu trae wget; curl puede no estar)
  if command -v wget >/dev/null 2>&1; then
    wget -qO "$2" "$1"
  elif command -v curl >/dev/null 2>&1; then
    curl -fsSLo "$2" "$1"
  else
    apt-get "${APT_OPCIONES[@]}" install wget
    wget -qO "$2" "$1"
  fi
}

arquitectura_soportada() {   # arquitectura_soportada "amd64 arm64"
  [[ " $1 " == *" $(dpkg --print-architecture) "* ]]
}

repo_vscode() {
  local tmp
  if ! arquitectura_soportada "amd64 arm64 armhf"; then
    aviso "Visual Studio Code no está disponible para $(dpkg --print-architecture); se omite."
    return 0
  fi
  info "Añadiendo el repositorio de Visual Studio Code (Microsoft)..."
  command -v gpg >/dev/null 2>&1 || apt-get "${APT_OPCIONES[@]}" install gpg
  tmp=$(mktemp)
  descargar https://packages.microsoft.com/keys/microsoft.asc "$tmp"
  gpg --dearmor --yes -o "$DIR_KEYRINGS/microsoft.gpg" "$tmp"
  rm -f "$tmp"
  chmod 644 "$DIR_KEYRINGS/microsoft.gpg"
  if [ -e "$DIR_FUENTES/vscode.list" ]; then
    info "Ya existe $DIR_FUENTES/vscode.list; se usa ese repositorio."
  else
    cat > "$DIR_FUENTES/vscode.sources" <<EOF
Types: deb
URIs: https://packages.microsoft.com/repos/code
Suites: stable
Components: main
Architectures: amd64,arm64,armhf
Signed-By: $DIR_KEYRINGS/microsoft.gpg
EOF
  fi
  # El paquete "code" pregunta si añadir su propio repositorio: ya está añadido
  echo "code code/add-microsoft-repo boolean false" | debconf-set-selections
  PAQUETES_EXTERNOS+=(code)
}

repo_brave() {
  if ! arquitectura_soportada "amd64 arm64"; then
    aviso "Brave no está disponible para $(dpkg --print-architecture); se omite."
    return 0
  fi
  info "Añadiendo el repositorio de Brave..."
  descargar https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg \
            "$DIR_KEYRINGS/brave-browser-archive-keyring.gpg"
  chmod 644 "$DIR_KEYRINGS/brave-browser-archive-keyring.gpg"
  if [ -e "$DIR_FUENTES/brave-browser-release.list" ]; then
    info "Ya existe $DIR_FUENTES/brave-browser-release.list; se usa ese repositorio."
  else
    cat > "$DIR_FUENTES/brave-browser-release.sources" <<EOF
Types: deb
URIs: https://brave-browser-apt-release.s3.brave.com
Suites: stable
Components: main
Architectures: amd64 arm64
Signed-By: $DIR_KEYRINGS/brave-browser-archive-keyring.gpg
EOF
  fi
  PAQUETES_EXTERNOS+=(brave-browser)
}

instalar_aplicaciones_externas() {
  PAQUETES_EXTERNOS=()
  si_marcada vscode repo_vscode
  si_marcada brave  repo_brave
  [ "${#PAQUETES_EXTERNOS[@]}" -gt 0 ] || return 0
  info "Actualizando la lista de paquetes con los repositorios nuevos..."
  apt-get update -y
  info "Instalando: ${PAQUETES_EXTERNOS[*]}"
  apt-get "${APT_OPCIONES[@]}" install "${PAQUETES_EXTERNOS[@]}"
}

# ---------- Ajustes de GNOME ----------
# Se cambian los valores POR DEFECTO para todos los usuarios con un fichero
# .gschema.override (igual que hace el paquete ubuntu-settings). No hace falta
# tener la sesión gráfica abierta y se aplica también a los usuarios nuevos.
# Si un usuario ya había cambiado un ajuste, se respeta su valor.
DIR_ESQUEMAS="/usr/share/glib-2.0/schemas"
FICHERO_OVERRIDE="$DIR_ESQUEMAS/99_linux-script.gschema.override"
# esquema|clave|valor (en formato GVariant: textos entre comillas simples)|descripción
AJUSTES_GNOME=(
  "org.gnome.desktop.interface|color-scheme|'prefer-dark'|Tema oscuro"
  "org.gnome.desktop.interface|gtk-theme|'Yaru-dark'|Tema oscuro en las aplicaciones GTK3"
  "org.gnome.desktop.interface|show-battery-percentage|true|Porcentaje de batería en la barra superior"
  "org.gnome.desktop.interface|clock-show-weekday|true|Día de la semana en el reloj"
  "org.gnome.mutter|center-new-windows|true|Abrir las ventanas nuevas centradas"
  "org.gnome.shell.extensions.dash-to-dock|dock-position|'BOTTOM'|Dock en la parte inferior"
  "org.gnome.shell.extensions.dash-to-dock|click-action|'minimize'|Minimizar al hacer clic en el icono del dock"
)

esquema_existe() {
  if command -v gsettings >/dev/null 2>&1; then
    gsettings list-schemas 2>/dev/null | grep -qxF "$1"
  else
    [ -f "$DIR_ESQUEMAS/$1.gschema.xml" ]
  fi
}

configurar_gnome() {
  local linea esquema clave valor desc anterior="" aplicados=0
  if [ ! -d "$DIR_ESQUEMAS" ] || ! command -v glib-compile-schemas >/dev/null 2>&1; then
    aviso "No se encuentran los esquemas de GNOME; no se aplican los ajustes del escritorio."
    return 0
  fi
  info "Escribiendo los ajustes de GNOME en $FICHERO_OVERRIDE..."
  {
    echo "# Generado por linux-script ($(date +%Y%m%d-%H%M%S))"
    for linea in "${AJUSTES_GNOME[@]}"; do
      IFS='|' read -r esquema clave valor desc <<< "$linea"
      if ! esquema_existe "$esquema"; then
        aviso "No existe el esquema $esquema; se omite: $desc" >&2
        continue
      fi
      if [ "$esquema" != "$anterior" ]; then
        echo; echo "[$esquema]"; anterior="$esquema"
      fi
      echo "# $desc"
      echo "$clave=$valor"
      aplicados=$((aplicados + 1))
    done
  } > "$FICHERO_OVERRIDE.tmp"

  if [ "$aplicados" -eq 0 ]; then
    rm -f "$FICHERO_OVERRIDE.tmp"
    aviso "No se ha podido aplicar ningún ajuste de GNOME."
    return 0
  fi
  mv -f "$FICHERO_OVERRIDE.tmp" "$FICHERO_OVERRIDE"
  if ! glib-compile-schemas --strict "$DIR_ESQUEMAS"; then
    rm -f "$FICHERO_OVERRIDE"
    glib-compile-schemas "$DIR_ESQUEMAS"
    error "Los ajustes de GNOME no son válidos; se ha eliminado $FICHERO_OVERRIDE."
    return 1
  fi
  aviso "Los ajustes de GNOME se verán al cerrar e iniciar sesión."
}

# ---------- Prompt de root en rojo ----------
prompt_root_rojo() {
  local bashrc=/root/.bashrc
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
    printf '¿Nombre del equipo? [%s] (Intro para mantenerlo): ' "$actual" >/dev/tty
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

  # /etc/hosts: sustituye la línea 127.0.1.1 (la que usa Ubuntu para el nombre del equipo)
  # y la coloca justo después de la de 127.0.0.1; si no existe ésta, la añade al final.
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

# ---------- Menú de selección ----------
# Cada cambio tiene un identificador y si está marcado (1) o no (0).
# Un paquete de apt se añade como "pkg:nombre".
TAREAS=(nombre actualizar pkg:openssh-server pkg:curl pkg:git pkg:vim pkg:htop pkg:build-essential pkg:gnome-tweaks pkg:gnome-shell-extension-manager vscode brave ssh cortafuegos flatpak gnome prompt reiniciar)
SELECCION=(1   1          1                  1        1       1       1        1                  1                1                                1      1     1   1           1       1     1      0)
# "reiniciar" va siempre al final y no está marcado por defecto.
descripcion_tarea() {
  case "$1" in
    nombre)       echo "Cambiar el nombre del equipo y añadirlo a /etc/hosts como nombre.${DOMINIO_LOCAL}" ;;
    actualizar)   echo "Actualizar el sistema (apt full-upgrade y autoremove)" ;;
    pkg:*)        local p="${1#pkg:}"
                  if dpkg -s "$p" >/dev/null 2>&1; then echo "Instalar $p (ya instalado)"
                  else echo "Instalar $p"; fi ;;
    vscode)       if dpkg -s code >/dev/null 2>&1; then echo "Instalar Visual Studio Code (ya instalado)"
                  else echo "Instalar Visual Studio Code (repositorio oficial de Microsoft)"; fi ;;
    brave)        if dpkg -s brave-browser >/dev/null 2>&1; then echo "Instalar el navegador Brave (ya instalado)"
                  else echo "Instalar el navegador Brave (repositorio oficial de Brave)"; fi ;;
    ssh)          echo "Activar y arrancar el servicio SSH" ;;
    cortafuegos)  echo "Activar el cortafuegos ufw (permitiendo SSH si está instalado)" ;;
    flatpak)      echo "Instalar Flatpak y añadir el repositorio Flathub" ;;
    gnome)        echo "Ajustes de GNOME: tema oscuro, % de batería, dock abajo, etc." ;;
    prompt)       echo "Poner el prompt de root en rojo" ;;
    reiniciar)    echo "Reiniciar el equipo al terminar" ;;
  esac
}
seleccionada() {   # ¿está marcada la tarea con este identificador?
  local i
  for i in "${!TAREAS[@]}"; do
    [ "${TAREAS[$i]}" = "$1" ] && { [ "${SELECCION[$i]}" = 1 ]; return; }
  done
  return 1
}

mostrar_menu() {
  local i marca
  {
    echo
    echo "Cambios que puede hacer el script:"
    for i in "${!TAREAS[@]}"; do
      if [ "${SELECCION[$i]}" = 1 ]; then marca="[x]"; else marca="[ ]"; fi
      printf '  %2d) %s %s\n' "$((i + 1))" "$marca" "$(descripcion_tarea "${TAREAS[$i]}")"
    done
    echo
    echo "Escribe los números para marcar/desmarcar (p. ej.: 2 5), \"t\" = todos, \"n\" = ninguno,"
    echo "Intro = continuar, \"q\" = salir sin hacer nada."
  } >/dev/tty
}

elegir_tareas() {
  local respuesta n i
  if ! hay_tty; then
    aviso "Sin terminal interactiva: se aplicarán los cambios marcados por defecto."
    return
  fi
  while true; do
    mostrar_menu
    printf '> ' >/dev/tty
    IFS= read -r respuesta </dev/tty || respuesta=""
    case "$respuesta" in
      "")      return ;;
      q|Q)     info "Saliendo sin hacer cambios."; exit 0 ;;
      t|T)     for i in "${!SELECCION[@]}"; do SELECCION[$i]=1; done ;;
      n|N)     for i in "${!SELECCION[@]}"; do SELECCION[$i]=0; done ;;
      *)       for n in ${respuesta//,/ }; do
                 if [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -ge 1 ] && [ "$n" -le "${#TAREAS[@]}" ]; then
                   i=$((n - 1)); SELECCION[$i]=$((1 - SELECCION[$i]))
                 else
                   error "Opción no válida: $n"
                 fi
               done ;;
    esac
  done
}

confirmar() {
  local respuesta linea esquema clave valor desc
  hay_tty || return 0
  {
    echo
    echo "Se va a aplicar:"
    seleccionada nombre      && echo "  - Nombre del equipo: $NOMBRE_EQUIPO ($NOMBRE_EQUIPO.$DOMINIO_LOCAL en $FICHERO_HOSTS)"
    seleccionada actualizar  && echo "  - Actualizar el sistema (apt full-upgrade)"
    [ "${#PAQUETES[@]}" -gt 0 ] && echo "  - Instalar: ${PAQUETES[*]}"
    seleccionada vscode      && echo "  - Instalar Visual Studio Code (añade el repositorio de Microsoft)"
    seleccionada brave       && echo "  - Instalar Brave (añade el repositorio de Brave)"
    seleccionada ssh        && echo "  - Activar y arrancar el servicio SSH"
    seleccionada cortafuegos && echo "  - Activar el cortafuegos ufw"
    seleccionada flatpak     && echo "  - Instalar Flatpak y añadir Flathub"
    if seleccionada gnome; then
      echo "  - Ajustes de GNOME (por defecto para todos los usuarios):"
      for linea in "${AJUSTES_GNOME[@]}"; do
        IFS='|' read -r esquema clave valor desc <<< "$linea"
        echo "      $desc"
      done
    fi
    seleccionada prompt      && echo "  - Prompt de root en rojo"
    seleccionada reiniciar   && echo "  - Reiniciar el equipo al terminar"
    printf '¿Continuar? [S/n]: '
  } >/dev/tty
  IFS= read -r respuesta </dev/tty || respuesta=""
  case "$respuesta" in
    ""|s|S|si|SI|sí|Sí|y|Y) return 0 ;;
    *) info "Cancelado. No se ha hecho ningún cambio."; exit 0 ;;
  esac
}

# Ejecuta la función $2 si la tarea $1 está marcada. Se usa "if" y no "&&"
# para que "set -e" siga deteniendo el script si la función falla.
si_marcada() {
  if seleccionada "$1"; then "$2"; fi
}

principal() {
  local t
  elegir_tareas

  PAQUETES=()
  for t in "${TAREAS[@]}"; do
    [[ "$t" == pkg:* ]] && seleccionada "$t" && PAQUETES+=("${t#pkg:}")
  done
  if [[ " ${SELECCION[*]} " != *" 1 "* ]]; then
    info "No has seleccionado ningún cambio."
    exit 0
  fi

  # Las preguntas van antes de instalar para no tener que esperar a que acabe apt
  si_marcada nombre preguntar_nombre_equipo
  confirmar

  si_marcada nombre      configurar_nombre_equipo
  si_marcada actualizar  actualizar_sistema
  instalar_paquetes
  instalar_aplicaciones_externas
  si_marcada ssh        activar_ssh
  si_marcada cortafuegos configurar_cortafuegos
  si_marcada flatpak     configurar_flatpak
  si_marcada gnome       configurar_gnome
  si_marcada prompt      prompt_root_rojo
  return 0
}

main() {
  comprobar_root
  comprobar_ubuntu
  actualizar_lista_paquetes
  principal
  info "¡Terminado!"
  if seleccionada reiniciar; then
    reiniciar_equipo
  elif seleccionada prompt; then
    info "Abre una nueva sesión de root (o ejecuta: source /root/.bashrc) para ver el prompt rojo."
  fi
}

main "$@"
