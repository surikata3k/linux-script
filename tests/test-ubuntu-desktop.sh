#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154,SC2329  # las pruebas fijan variables y sustituyen comandos que usan los scripts cargados
# Pruebas de las funciones propias de ubuntu-desktop.sh que no necesitan GNOME.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
cargar ubuntu-desktop.sh

echo "-- Detección de máquina virtual"
probar_virt() {   # probar_virt TIPO -> paquetes de máquina virtual marcados
  local p marcados=()
  # shellcheck disable=SC2329  # se usa a través de detectar_virtualizacion
  systemd-detect-virt() { echo "$TIPO_VIRT"; [ "$TIPO_VIRT" != none ]; }
  TIPO_VIRT="$1"
  for p in open-vm-tools open-vm-tools-desktop spice-vdagent qemu-guest-agent virtualbox-guest-x11; do
    marcar_opcion "pkg:$p" 0
  done
  preseleccionar_virtualizacion >/dev/null
  for p in open-vm-tools open-vm-tools-desktop spice-vdagent qemu-guest-agent virtualbox-guest-x11; do
    seleccionada "pkg:$p" && marcados+=("$p")
  done
  echo "${marcados[*]}"
}
igual "VMware"         "$(probar_virt vmware)" "open-vm-tools open-vm-tools-desktop"
igual "KVM"            "$(probar_virt kvm)"    "spice-vdagent qemu-guest-agent"
igual "VirtualBox"     "$(probar_virt oracle)" "virtualbox-guest-x11"
igual "equipo físico"  "$(probar_virt none)"   ""

echo "-- Favoritos del dock"
DIR_APLICACIONES="$TMP_PRUEBA/apps"; DIR_APLICACIONES_SNAP="$TMP_PRUEBA/snap"
mkdir -p "$DIR_APLICACIONES" "$DIR_APLICACIONES_SNAP"
touch "$DIR_APLICACIONES/org.gnome.Ptyxis.desktop" "$DIR_APLICACIONES/org.gnome.Terminal.desktop" \
      "$DIR_APLICACIONES/brave-browser.desktop" "$DIR_APLICACIONES_SNAP/code_code.desktop"
igual "quita Firefox, App Center y Ayuda; añade terminal, VS Code (snap) y Brave" \
  "$(nuevos_favoritos "['firefox_firefox.desktop', 'org.gnome.Nautilus.desktop', 'snap-store_snap-store.desktop', 'org.gnome.Yelp.desktop', 'yelp.desktop']")" \
  "['org.gnome.Nautilus.desktop', 'org.gnome.Ptyxis.desktop', 'code_code.desktop', 'brave-browser.desktop']"
igual "no duplica las que ya están" \
  "$(nuevos_favoritos "['brave-browser.desktop', 'org.gnome.Ptyxis.desktop']")" \
  "['brave-browser.desktop', 'org.gnome.Ptyxis.desktop', 'code_code.desktop']"
igual "lista vacía" "$(nuevos_favoritos "@as []")" \
  "['org.gnome.Ptyxis.desktop', 'code_code.desktop', 'brave-browser.desktop']"

echo "-- Fuente de la terminal"
gsettings() { echo "'Ubuntu Sans Mono 11'"; }
igual "familia del sistema a tamaño 12" "$(fuente_terminal)" "Ubuntu Sans Mono 12"
gsettings() { return 1; }
igual "sin GNOME: Monospace 12" "$(fuente_terminal)" "Monospace 12"

echo "-- Tema Yaru con el color de acento"
DIR_TEMAS="$TMP_PRUEBA/themes"; DIR_ICONOS="$TMP_PRUEBA/icons"
mkdir -p "$DIR_TEMAS" "$DIR_ICONOS"
contiene "sin la variante: Yaru-dark" "$(ajustes_tema_yaru)" "gtk-theme|'Yaru-dark'"
mkdir -p "$DIR_TEMAS/Yaru-prussiangreen-dark" "$DIR_ICONOS/Yaru-prussiangreen"
contiene "con la variante: Yaru-prussiangreen-dark" "$(ajustes_tema_yaru)" "gtk-theme|'Yaru-prussiangreen-dark'"
contiene "iconos Yaru-prussiangreen" "$(ajustes_tema_yaru)" "icon-theme|'Yaru-prussiangreen'"

echo "-- Arquitecturas"
dpkg() { echo amd64; }
cierto "amd64 soportada"  arquitectura_soportada "amd64 arm64"
dpkg() { echo i386; }
falso  "i386 no soportada" arquitectura_soportada "amd64 arm64"

terminar
