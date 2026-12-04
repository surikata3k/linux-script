#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154,SC2329  # las pruebas fijan variables y sustituyen comandos que usan los scripts cargados
# Prueba los repositorios de VS Code y Brave de ubuntu-desktop.sh: descarga las claves en una
# carpeta temporal (sin instalar nada) y comprueba que validan la firma del repositorio real.
# Necesita conexión a Internet, gpgv y wget o curl.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
requiere gpgv gpg
command -v wget >/dev/null 2>&1 || command -v curl >/dev/null 2>&1 || omitir "faltan wget y curl"
cargar ubuntu-desktop.sh

bajar() { if command -v wget >/dev/null 2>&1; then wget -qO "$2" "$1"; else curl -fsSLo "$2" "$1"; fi; }
bajar https://packages.microsoft.com/repos/code/dists/stable/InRelease "$TMP_PRUEBA/ms.InRelease" \
  || omitir "sin conexión a Internet"

# shellcheck disable=SC2329  # funciones que sustituyen a los comandos reales
apt-get() { echo "[apt-get $*]"; }
# shellcheck disable=SC2329
debconf-set-selections() { cat >/dev/null; }
# shellcheck disable=SC2329
dpkg() { echo amd64; }
DIR_KEYRINGS="$TMP_PRUEBA/keyrings"; DIR_FUENTES="$TMP_PRUEBA/sources"
mkdir -p "$DIR_KEYRINGS" "$DIR_FUENTES"
LISTAS_MENU=("APLICACIONES:SEL_APLICACIONES")
marcar_opcion vscode 1; marcar_opcion brave 1

salida=$(instalar_aplicaciones_externas 2>&1)
contiene "instala code y brave-browser" "$salida" "install code brave-browser"
contiene "repositorio de VS Code" "$(cat "$DIR_FUENTES/vscode.sources")" "URIs: https://packages.microsoft.com/repos/code"
contiene "repositorio de Brave"   "$(cat "$DIR_FUENTES/brave-browser-release.sources")" "URIs: https://brave-browser-apt-release.s3.brave.com"

bajar https://brave-browser-apt-release.s3.brave.com/dists/stable/InRelease "$TMP_PRUEBA/brave.InRelease"
cierto "la clave de Microsoft valida su repositorio" \
  gpgv --keyring "$DIR_KEYRINGS/microsoft.gpg" "$TMP_PRUEBA/ms.InRelease"
cierto "la clave de Brave valida su repositorio" \
  gpgv --keyring "$DIR_KEYRINGS/brave-browser-archive-keyring.gpg" "$TMP_PRUEBA/brave.InRelease"

terminar
