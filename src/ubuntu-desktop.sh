#!/usr/bin/env bash
#
# ubuntu-desktop.sh — Configuración inicial de Ubuntu Desktop recién instalado
#                     (nombre del equipo, aplicaciones y paquetes a elegir, VS Code, Brave,
#                     SSH, cortafuegos, ajustes de GNOME, dock, terminal Dracula y
#                     prompt de root en rojo)
#
# Ejecución en una línea (desde la sesión gráfica del usuario, con sudo):
#   wget -qO- https://raw.githubusercontent.com/surikata3k/linux-script/main/ubuntu-desktop.sh | sudo bash
#
set -Eeuo pipefail

# @incluir comun.sh

# ---------- Comprobaciones previas ----------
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

# ---------- Usuario de la sesión gráfica ----------
# Los ajustes del escritorio se guardan como valores por defecto para todos los
# usuarios y, además, se aplican al momento al usuario que ha ejecutado sudo si
# tiene la sesión gráfica abierta (si no, ya tendría sus propios valores guardados
# y no vería los nuevos valores por defecto).
USUARIO_ESCRITORIO=""
detectar_usuario_escritorio() {
  local u dir
  u="${SUDO_USER:-}"
  if [ -z "$u" ] || [ "$u" = root ]; then
    u=""
    for dir in /run/user/*/; do   # primer usuario (no root) con sesión abierta
      [ -S "${dir}bus" ] || continue
      u=$(id -nu "$(basename "$dir")" 2>/dev/null) || continue
      [ "$u" != root ] && break
      u=""
    done
  fi
  USUARIO_ESCRITORIO="$u"
}

sesion_usuario_activa() {
  [ -n "$USUARIO_ESCRITORIO" ] && [ -S "/run/user/$(id -u "$USUARIO_ESCRITORIO")/bus" ]
}

como_usuario() {   # ejecuta un comando en la sesión gráfica del usuario
  runuser -u "$USUARIO_ESCRITORIO" -- env \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u "$USUARIO_ESCRITORIO")/bus" \
    XDG_CURRENT_DESKTOP="ubuntu:GNOME" "$@"
}

# ---------- Paquetes ----------
actualizar_sistema() {
  info "Actualizando el sistema (apt full-upgrade)..."
  apt-get "${APT_OPCIONES[@]}" full-upgrade
  apt-get -y autoremove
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

# ---------- Flatpak + Flathub ----------
configurar_flatpak() {
  info "Instalando Flatpak y añadiendo el repositorio Flathub..."
  apt-get "${APT_OPCIONES[@]}" install flatpak
  flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
  aviso "Las aplicaciones de Flathub aparecerán en el menú tras cerrar e iniciar sesión."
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

# ---------- Ajustes del escritorio (dconf) ----------
# Los valores se escriben en la base de datos de sistema de dconf
# (/etc/dconf/db/local.d/), que tiene prioridad sobre los valores por defecto de
# Ubuntu (incluidos los de la sesión "ubuntu") y sirve también para rutas como los
# perfiles de la terminal. Cada usuario puede cambiarlos después.
# Formato de cada ajuste: ruta|clave|valor (GVariant: textos entre comillas simples)|descripción
DIR_DCONF="/etc/dconf"

activar_perfil_dconf() {
  local perfil="$DIR_DCONF/profile/user"
  mkdir -p "$DIR_DCONF/profile" "$DIR_DCONF/db/local.d"
  if [ ! -f "$perfil" ]; then
    printf 'user-db:user\nsystem-db:local\n' > "$perfil"
  elif ! grep -qx 'system-db:local' "$perfil"; then
    copia_seguridad "$perfil"
    echo 'system-db:local' >> "$perfil"
  fi
}

# escribir_ajustes_sistema NOMBRE_FICHERO AJUSTE...
escribir_ajustes_sistema() {
  local fichero="$DIR_DCONF/db/local.d/$1" ajuste ruta clave valor desc anterior=""
  shift
  activar_perfil_dconf
  {
    echo "# Generado por linux-script ($SELLO)"
    for ajuste in "$@"; do
      IFS='|' read -r ruta clave valor desc <<< "$ajuste"
      ruta="${ruta#/}"; ruta="${ruta%/}"
      if [ "$ruta" != "$anterior" ]; then
        echo; echo "[$ruta]"; anterior="$ruta"
      fi
      echo "# $desc"
      echo "$clave=$valor"
    done
  } > "$fichero"
  command -v dconf >/dev/null 2>&1 || apt-get "${APT_OPCIONES[@]}" install dconf-cli
  dconf update
  info "Ajustes guardados en $fichero (valores por defecto para todos los usuarios)."
}

# aplicar_ajustes_usuario AJUSTE...  (al usuario con la sesión abierta, al momento)
aplicar_ajustes_usuario() {
  local ajuste ruta clave valor desc
  sesion_usuario_activa || return 0
  for ajuste in "$@"; do
    IFS='|' read -r ruta clave valor desc <<< "$ajuste"
    ruta="/${ruta#/}"; ruta="${ruta%/}/"
    if ! como_usuario dconf write "$ruta$clave" "$valor"; then
      aviso "No se ha podido aplicar a '$USUARIO_ESCRITORIO': $desc"
    fi
  done
  info "Ajustes aplicados también a la sesión de '$USUARIO_ESCRITORIO'."
}

aviso_sin_sesion() {
  sesion_usuario_activa && return 0
  aviso "No hay ninguna sesión gráfica abierta: los ajustes se verán al iniciar sesión,"
  aviso "salvo para los usuarios que ya hubieran cambiado esas opciones."
}

# ---------- Ajustes generales de GNOME ----------
COLOR_ACENTO="teal"
YARU_ACENTO="prussiangreen"   # variante de Yaru más parecida a teal (no existe Yaru-teal)
COLOR_FONDO="${COLOR_FONDO:-#98D8C8}"   # fondo de pantalla: color sólido tipo menta
DIR_TEMAS="/usr/share/themes"
DIR_ICONOS="/usr/share/icons"
AJUSTES_GNOME=(
  "/org/gnome/desktop/interface/|color-scheme|'prefer-dark'|Tema oscuro"
  "/org/gnome/desktop/interface/|accent-color|'$COLOR_ACENTO'|Color de acento $COLOR_ACENTO"
  "/org/gnome/desktop/interface/|show-battery-percentage|true|Porcentaje de batería en la barra superior"
  "/org/gnome/desktop/interface/|clock-show-weekday|true|Día de la semana en el reloj"
  "/org/gnome/mutter/|center-new-windows|true|Abrir las ventanas nuevas centradas"
  "/org/gnome/desktop/background/|picture-uri|''|Fondo de pantalla sin imagen"
  "/org/gnome/desktop/background/|picture-uri-dark|''|Fondo de pantalla sin imagen (tema oscuro)"
  "/org/gnome/desktop/background/|picture-options|'none'|Fondo de pantalla sin imagen"
  "/org/gnome/desktop/background/|color-shading-type|'solid'|Fondo de pantalla de color sólido"
  "/org/gnome/desktop/background/|primary-color|'$COLOR_FONDO'|Color del fondo de pantalla (menta)"
)

ajustes_tema_yaru() {   # tema GTK3 e iconos de Yaru con el color de acento, si existen
  local i="/org/gnome/desktop/interface/"
  if [ -d "$DIR_TEMAS/Yaru-$YARU_ACENTO-dark" ]; then
    echo "$i|gtk-theme|'Yaru-$YARU_ACENTO-dark'|Tema oscuro con acento $COLOR_ACENTO en las aplicaciones GTK3"
  else
    echo "$i|gtk-theme|'Yaru-dark'|Tema oscuro en las aplicaciones GTK3"
  fi
  if [ -d "$DIR_ICONOS/Yaru-$YARU_ACENTO" ]; then
    echo "$i|icon-theme|'Yaru-$YARU_ACENTO'|Iconos con acento $COLOR_ACENTO"
  fi
}

configurar_gnome() {
  local ajustes=()
  info "Aplicando los ajustes generales de GNOME..."
  mapfile -t ajustes < <(ajustes_tema_yaru)
  ajustes=("${AJUSTES_GNOME[@]}" "${ajustes[@]}")
  escribir_ajustes_sistema 50-linux-script-gnome "${ajustes[@]}"
  aplicar_ajustes_usuario "${ajustes[@]}"
  aviso_sin_sesion
}

# ---------- Dock ----------
RUTA_DOCK="/org/gnome/shell/extensions/dash-to-dock/"
AJUSTES_DOCK=(
  "$RUTA_DOCK|dock-position|'BOTTOM'|Dock en la parte inferior"
  "$RUTA_DOCK|show-apps-at-top|true|Botón de mostrar aplicaciones al principio del dock (a la izquierda)"
  "$RUTA_DOCK|show-apps-always-in-the-edge|true|Botón de mostrar aplicaciones siempre en el extremo"
  "$RUTA_DOCK|click-action|'minimize'|Minimizar al hacer clic en el icono del dock"
  "$RUTA_DOCK|dash-max-icon-size|26|Iconos del dock de 26 px"
)
# Aplicaciones que se quitan del dock: Firefox, App Center y Ayuda
DOCK_QUITAR='^(firefox|snap-store|org\.gnome\.Yelp|yelp)'
DIR_APLICACIONES="/usr/share/applications"
DIR_APLICACIONES_SNAP="/var/lib/snapd/desktop/applications"

existe_aplicacion() {   # ¿existe el .desktop (de apt o de snap)?
  [ -f "$DIR_APLICACIONES/$1" ] || [ -f "$DIR_APLICACIONES_SNAP/$1" ]
}

primera_aplicacion() {   # escribe el primer .desktop que exista de los indicados
  local d
  for d in "$@"; do
    if existe_aplicacion "$d"; then echo "$d"; return; fi
  done
}

aplicaciones_a_fijar() {   # terminal, VS Code y Brave (solo si están instaladas, de apt o snap)
  primera_aplicacion org.gnome.Ptyxis.desktop org.gnome.Terminal.desktop org.gnome.Console.desktop
  primera_aplicacion code.desktop code_code.desktop
  primera_aplicacion brave-browser.desktop brave_brave.desktop
}

# nuevos_favoritos "['a.desktop', 'b.desktop']" -> lista sin las que se quitan y con las nuevas
nuevos_favoritos() {
  local lista="" app
  while IFS= read -r app; do
    [ -n "$app" ] && lista+="${lista:+, }'$app'"
  done < <(
    { grep -oE "'[^']+'" <<< "$1" | tr -d "'" | grep -vE "$DOCK_QUITAR" || true
      aplicaciones_a_fijar; } | awk '!visto[$0]++'
  )
  echo "[$lista]"
}

configurar_dock() {
  local defecto actual
  info "Configurando el dock..."
  # Favoritos por defecto de Ubuntu (sin tener en cuenta lo que haya cambiado cada usuario)
  defecto=$(XDG_CURRENT_DESKTOP=ubuntu:GNOME GSETTINGS_BACKEND=memory \
            gsettings get org.gnome.shell favorite-apps 2>/dev/null || echo "[]")
  escribir_ajustes_sistema 50-linux-script-dock "${AJUSTES_DOCK[@]}" \
    "/org/gnome/shell/|favorite-apps|$(nuevos_favoritos "$defecto")|Aplicaciones fijadas en el dock"

  if sesion_usuario_activa; then
    actual=$(como_usuario gsettings get org.gnome.shell favorite-apps 2>/dev/null || echo "$defecto")
    aplicar_ajustes_usuario "${AJUSTES_DOCK[@]}" \
      "/org/gnome/shell/|favorite-apps|$(nuevos_favoritos "$actual")|Aplicaciones fijadas en el dock"
  fi
  aviso_sin_sesion
}

# ---------- Tema Dracula para la terminal ----------
# Ubuntu 25.10 y posteriores usan Ptyxis (trae la paleta "dracula");
# Ubuntu 24.04 usa gnome-terminal (se definen los colores de Dracula).
PTYXIS_PERFIL="4c696e7578736372697074447261636c"   # perfil propio si el usuario no tiene ninguno
GTERM_PERFIL="b1dcc9dd-5262-4d8d-a863-c897e6d979b9" # perfil por defecto de gnome-terminal
DRACULA_PALETA="['#21222C', '#FF5555', '#50FA7B', '#F1FA8C', '#BD93F9', '#FF79C6', '#8BE9FD', '#F8F8F2', '#6272A4', '#FF6E6E', '#69FF94', '#FFFFA5', '#D6ACFF', '#FF92DF', '#A4FFFF', '#FFFFFF']"
TAMANO_FUENTE_TERMINAL=12

fuente_terminal() {   # fuente monoespaciada del sistema (p. ej. "Ubuntu Sans Mono") con el tamaño elegido
  local f
  f=$(XDG_CURRENT_DESKTOP=ubuntu:GNOME GSETTINGS_BACKEND=memory \
      gsettings get org.gnome.desktop.interface monospace-font-name 2>/dev/null || true)
  f=$(sed -E "s/^'(.*)'\$/\\1/; s/ +[0-9.]+\$//" <<< "$f")
  echo "${f:-Monospace} $TAMANO_FUENTE_TERMINAL"
}

ajustes_fuente_ptyxis() {   # en Ptyxis la fuente es común a todos los perfiles
  printf '%s\n' \
    "/org/gnome/Ptyxis/|use-system-font|false|Ptyxis: fuente propia" \
    "/org/gnome/Ptyxis/|font-name|'$(fuente_terminal)'|Ptyxis: fuente de tamaño $TAMANO_FUENTE_TERMINAL"
}

ajustes_gnome_terminal() {   # $1 = UUID del perfil de gnome-terminal
  local r="/org/gnome/terminal/legacy/profiles:/:$1/"
  printf '%s\n' \
    "$r|use-system-font|false|gnome-terminal: fuente propia" \
    "$r|font|'$(fuente_terminal)'|gnome-terminal: fuente de tamaño $TAMANO_FUENTE_TERMINAL" \
    "$r|use-theme-colors|false|gnome-terminal: no usar los colores del tema" \
    "$r|background-color|'#282A36'|gnome-terminal: fondo Dracula" \
    "$r|foreground-color|'#F8F8F2'|gnome-terminal: texto Dracula" \
    "$r|bold-color-same-as-fg|true|gnome-terminal: negrita del color del texto" \
    "$r|cursor-colors-set|true|gnome-terminal: colores del cursor" \
    "$r|cursor-background-color|'#F8F8F2'|gnome-terminal: cursor" \
    "$r|cursor-foreground-color|'#282A36'|gnome-terminal: texto bajo el cursor" \
    "$r|highlight-colors-set|true|gnome-terminal: colores de la selección" \
    "$r|highlight-background-color|'#44475A'|gnome-terminal: fondo de la selección" \
    "$r|highlight-foreground-color|'#F8F8F2'|gnome-terminal: texto seleccionado" \
    "$r|palette|$DRACULA_PALETA|gnome-terminal: paleta Dracula"
}

uuid_usuario() {   # uuid_usuario CLAVE_DCONF -> valor sin comillas (vacío si no hay)
  como_usuario dconf read "$1" 2>/dev/null | tr -d "'" || true
}

configurar_terminal() {
  local ajustes=() fuente=() uuid
  info "Poniendo el tema Dracula y la fuente de tamaño $TAMANO_FUENTE_TERMINAL en la terminal..."
  mapfile -t fuente < <(ajustes_fuente_ptyxis)
  mapfile -t ajustes < <(ajustes_gnome_terminal "$GTERM_PERFIL")
  ajustes+=(
    "${fuente[@]}"
    "/org/gnome/Ptyxis/|profile-uuids|['$PTYXIS_PERFIL']|Ptyxis: perfil por defecto"
    "/org/gnome/Ptyxis/|default-profile-uuid|'$PTYXIS_PERFIL'|Ptyxis: perfil por defecto"
    "/org/gnome/Ptyxis/Profiles/$PTYXIS_PERFIL/|palette|'dracula'|Ptyxis: paleta Dracula"
  )
  escribir_ajustes_sistema 50-linux-script-terminal "${ajustes[@]}"

  if sesion_usuario_activa; then
    # Si el usuario ya abrió la terminal, tiene su propio perfil: se cambia ese
    ajustes=()
    uuid=$(uuid_usuario /org/gnome/terminal/legacy/profiles:/default)
    mapfile -t ajustes < <(ajustes_gnome_terminal "${uuid:-$GTERM_PERFIL}")
    uuid=$(uuid_usuario /org/gnome/Ptyxis/default-profile-uuid)
    if [ -z "$uuid" ]; then
      uuid="$PTYXIS_PERFIL"
      ajustes+=(
        "/org/gnome/Ptyxis/|profile-uuids|['$uuid']|Ptyxis: perfil por defecto"
        "/org/gnome/Ptyxis/|default-profile-uuid|'$uuid'|Ptyxis: perfil por defecto"
      )
    fi
    ajustes+=("${fuente[@]}" "/org/gnome/Ptyxis/Profiles/$uuid/|palette|'dracula'|Ptyxis: paleta Dracula")
    aplicar_ajustes_usuario "${ajustes[@]}"
  fi
  aviso_sin_sesion
}

# ---------- Máquina virtual ----------
# Las herramientas para máquinas virtuales solo se marcan si el equipo es una máquina
# virtual del tipo correspondiente (systemd-detect-virt).
detectar_virtualizacion() {
  command -v systemd-detect-virt >/dev/null 2>&1 || return 0
  systemd-detect-virt --vm 2>/dev/null || true
}

preseleccionar_virtualizacion() {
  local virt
  virt=$(detectar_virtualizacion)
  VIRTUALIZACION="${virt:-none}"
  case "$VIRTUALIZACION" in
    vmware)   marcar_opcion pkg:open-vm-tools 1; marcar_opcion pkg:open-vm-tools-desktop 1 ;;
    kvm|qemu) marcar_opcion pkg:spice-vdagent 1; marcar_opcion pkg:qemu-guest-agent 1 ;;
    oracle)   marcar_opcion pkg:virtualbox-guest-x11 1 ;;
  esac
  if [ "$VIRTUALIZACION" != none ]; then
    info "Máquina virtual detectada: $VIRTUALIZACION"
  fi
}

# ---------- Menús de selección ----------
# Cada opción tiene un identificador y si está marcada (1) o no (0).
# Un paquete de apt se añade como "pkg:nombre".
APLICACIONES=(pkg:openssh-server pkg:curl pkg:git pkg:vim pkg:htop pkg:build-essential pkg:gnome-tweaks pkg:gnome-shell-extension-manager vscode brave flatpak pkg:open-vm-tools pkg:open-vm-tools-desktop pkg:spice-vdagent pkg:qemu-guest-agent pkg:virtualbox-guest-x11)
# shellcheck disable=SC2034  # se usa a través de LISTAS_MENU
SEL_APLICACIONES=(1              1        1       1       1        1                  1                1                                1      1     1       0                 0                         0                 0                    0)
# Las herramientas de máquina virtual se marcan en preseleccionar_virtualizacion().

TAREAS=(actualizar ssh cortafuegos gnome dock terminal prompt reiniciar)
# shellcheck disable=SC2034  # se usa a través de LISTAS_MENU
SEL_TAREAS=(1      1   1           1     1    1        1      0)
# "reiniciar" va siempre al final y no está marcado por defecto.

LISTAS_MENU=("APLICACIONES:SEL_APLICACIONES" "TAREAS:SEL_TAREAS")
VIRTUALIZACION="none"

descripcion() {
  local p
  case "$1" in
    pkg:open-vm-tools)         p="open-vm-tools (máquinas virtuales VMware)" ;;
    pkg:open-vm-tools-desktop) p="open-vm-tools-desktop (VMware: copiar/pegar y ajuste de pantalla)" ;;
    pkg:spice-vdagent)         p="spice-vdagent (KVM/QEMU/Proxmox: copiar/pegar y ajuste de pantalla)" ;;
    pkg:qemu-guest-agent)      p="qemu-guest-agent (KVM/QEMU/Proxmox: agente del sistema invitado)" ;;
    pkg:virtualbox-guest-x11)  p="virtualbox-guest-x11 (VirtualBox: copiar/pegar y ajuste de pantalla)" ;;
    pkg:*)                     p="${1#pkg:}" ;;
  esac
  case "$1" in
    pkg:*)        if dpkg -s "${1#pkg:}" >/dev/null 2>&1; then echo "$p (ya instalado)"; else echo "$p"; fi ;;
    vscode)       if dpkg -s code >/dev/null 2>&1; then echo "Visual Studio Code (ya instalado)"
                  else echo "Visual Studio Code (repositorio oficial de Microsoft)"; fi ;;
    brave)        if dpkg -s brave-browser >/dev/null 2>&1; then echo "Navegador Brave (ya instalado)"
                  else echo "Navegador Brave (repositorio oficial de Brave)"; fi ;;
    flatpak)      echo "Flatpak con el repositorio Flathub" ;;
    actualizar)   echo "Actualizar el sistema (apt full-upgrade y autoremove)" ;;
    ssh)          echo "Activar y arrancar el servicio SSH" ;;
    cortafuegos)  echo "Activar el cortafuegos ufw (permitiendo SSH si está instalado)" ;;
    gnome)        echo "Ajustes de GNOME: tema oscuro, acento $COLOR_ACENTO, fondo menta, % de batería, día de la semana, ventanas centradas" ;;
    dock)         echo "Dock: abajo, iconos de 26 px, fijar terminal/VS Code/Brave, quitar Firefox/App Center/Ayuda, botón de aplicaciones a la izquierda" ;;
    terminal)     echo "Terminal: tema Dracula y fuente de tamaño $TAMANO_FUENTE_TERMINAL (Ptyxis y gnome-terminal)" ;;
    prompt)       echo "Poner el prompt de root en rojo" ;;
    reiniciar)    echo "Reiniciar el equipo al terminar" ;;
  esac
}

confirmar() {
  local t apps=()
  hay_tty || return 0
  for t in "${APLICACIONES[@]}"; do
    [[ "$t" != pkg:* ]] && seleccionada "$t" && apps+=("$t")
  done
  {
    echo
    echo "Se va a aplicar:"
    echo "  - Nombre del equipo: $NOMBRE_EQUIPO ($NOMBRE_EQUIPO.$DOMINIO_LOCAL en $FICHERO_HOSTS)"
    [ "${#PAQUETES[@]}" -gt 0 ] && echo "  - Instalar paquetes: ${PAQUETES[*]}"
    [ "${#apps[@]}" -gt 0 ]     && echo "  - Instalar aplicaciones: ${apps[*]}"
    for t in "${TAREAS[@]}"; do
      seleccionada "$t" && echo "  - $(descripcion "$t")"
    done
    if [ -n "$USUARIO_ESCRITORIO" ]; then
      echo "  Los ajustes del escritorio se aplican por defecto a todos los usuarios y ahora a '$USUARIO_ESCRITORIO'."
    fi
  } >/dev/tty
  preguntar_continuar
}

principal() {
  local t
  if ! hay_tty; then
    aviso "Sin terminal interactiva: se aplicarán las opciones marcadas por defecto."
  fi

  # Primero las preguntas, para no tener que esperar a que acabe apt
  preguntar_nombre_equipo
  elegir_opciones "¿Qué aplicaciones y paquetes quieres instalar?" APLICACIONES SEL_APLICACIONES
  elegir_opciones "¿Qué cambios de configuración quieres aplicar?" TAREAS SEL_TAREAS

  PAQUETES=()
  for t in "${APLICACIONES[@]}"; do
    [[ "$t" == pkg:* ]] && seleccionada "$t" && PAQUETES+=("${t#pkg:}")
  done
  confirmar

  iniciar_registro ubuntu-desktop
  actualizar_lista_paquetes
  configurar_nombre_equipo
  si_marcada actualizar  actualizar_sistema
  instalar_paquetes
  instalar_aplicaciones_externas
  si_marcada flatpak     configurar_flatpak
  si_marcada ssh         activar_ssh
  si_marcada cortafuegos configurar_cortafuegos
  si_marcada gnome       configurar_gnome
  si_marcada dock        configurar_dock       # después de instalar: fija lo que exista
  si_marcada terminal    configurar_terminal
  si_marcada prompt      prompt_root_rojo
  return 0
}

main() {
  comprobar_root
  comprobar_ubuntu
  detectar_usuario_escritorio
  preseleccionar_virtualizacion
  principal
  info "¡Terminado!"
  if seleccionada reiniciar; then
    reiniciar_equipo
  elif seleccionada prompt; then
    info "Abre una nueva sesión de root (o ejecuta: source /root/.bashrc) para ver el prompt rojo."
  fi
}

# Las pruebas (tests/) cargan las funciones con LINUX_SCRIPT_TEST=1 sin ejecutar nada
[ "${LINUX_SCRIPT_TEST:-}" = 1 ] || main "$@"
