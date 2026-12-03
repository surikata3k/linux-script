#!/usr/bin/env bash
#
# ubuntu-setup.sh — Configuración inicial para Ubuntu 26.04 Desktop (sin NVIDIA):
#                   git, curl, tmux, htop, btop, Brave Browser, Visual Studio Code
#                   y ajustes de GNOME (modo oscuro, acento teal, dock abajo con
#                   iconos de 26px y fondo sólido color menta).
#
# Ejecución en una línea (como usuario normal, sin sudo):
#   curl -fsSL https://raw.githubusercontent.com/surikata3k/linux-script/main/ubuntu-setup.sh | bash
#
set -Eeuo pipefail

# ---------- Preferencias personalizables ----------
MINT_COLOR="${MINT_COLOR:-#98D8C8}"   # Color sólido tipo menta (ej. #98D8C8, #8FD3C1, #70C1B3)
DOCK_ICON_SIZE="${DOCK_ICON_SIZE:-26}"

# ---------- Colores y mensajes ----------
if [[ -t 1 ]]; then
  VERDE='\033[0;32m'; AMARILLO='\033[1;33m'; ROJO='\033[0;31m'; NC='\033[0m'
else
  VERDE=''; AMARILLO=''; ROJO=''; NC=''
fi
info()  { echo -e "${VERDE}[INFO]${NC}  $*"; }
aviso() { echo -e "${AMARILLO}[AVISO]${NC} $*"; }
error() { echo -e "${ROJO}[ERROR]${NC} $*" >&2; }
die()   { error "$*"; exit 1; }

trap 'error "Fallo en la línea $LINENO. Abortando."' ERR

# ---------- Comprobaciones previas ----------
if [[ "${EUID}" -eq 0 ]]; then
  die "No ejecutes este script como root ni con sudo. Lánzalo con tu usuario normal; pedirá sudo cuando haga falta."
fi

command -v sudo >/dev/null 2>&1 || die "sudo no está instalado."

if [[ -r /etc/os-release ]]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  info "Sistema detectado: ${PRETTY_NAME:-Ubuntu}"
fi

info "Validando permisos de sudo..."
sudo -v

# ---------- 1. Paquetes base y utilidades CLI ----------
info "Actualizando índices APT e instalando herramientas CLI (git, curl, tmux, htop, btop)..."
export DEBIAN_FRONTEND=noninteractive
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  ca-certificates \
  curl \
  gnupg \
  git \
  tmux \
  htop \
  btop

# ---------- 2. Repositorio oficial de Brave Browser ----------
info "Configurando repositorio oficial de Brave Browser..."
sudo mkdir -p -m 0755 /usr/share/keyrings /etc/apt/sources.list.d
sudo curl -fsSLo /usr/share/keyrings/brave-browser-archive-keyring.gpg \
  https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/brave-browser-release.sources \
  https://brave-browser-apt-release.s3.brave.com/brave-browser.sources
sudo chmod 0644 /usr/share/keyrings/brave-browser-archive-keyring.gpg

# ---------- 3. Repositorio oficial de Visual Studio Code ----------
info "Configurando repositorio oficial de Visual Studio Code..."
curl -fsSL https://packages.microsoft.com/keys/microsoft.asc \
  | sudo gpg --dearmor --yes -o /usr/share/keyrings/microsoft.gpg
sudo chmod 0644 /usr/share/keyrings/microsoft.gpg

sudo tee /etc/apt/sources.list.d/vscode.sources >/dev/null <<'EOF'
Types: deb
URIs: https://packages.microsoft.com/repos/code
Suites: stable
Components: main
Architectures: amd64,arm64,armhf
Signed-By: /usr/share/keyrings/microsoft.gpg
EOF

# ---------- 4. Instalación de Brave y VS Code ----------
info "Instalando Brave Browser y Visual Studio Code..."
sudo apt-get update
sudo apt-get install -y brave-browser code

# ---------- 5. Configuración de GNOME ----------
configure_gnome() {
  if ! command -v gsettings >/dev/null 2>&1; then
    aviso "gsettings no está disponible; se omite la configuración de GNOME."
    return 0
  fi

  # Asegura acceso al bus de sesión D-Bus si se ejecuta sin la variable exportada
  if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]] && [[ -S "/run/user/$(id -u)/bus" ]]; then
    export DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus"
  fi

  set_gsetting() {
    local schema="$1"
    local key="$2"
    local value="$3"
    if gsettings writable "${schema}" "${key}" >/dev/null 2>&1; then
      gsettings set "${schema}" "${key}" "${value}"
    else
      aviso "No se pudo escribir ${schema} ${key} (esquema o clave no disponible)."
    fi
  }

  info "Aplicando modo oscuro y color de acento Teal en GNOME..."
  set_gsetting org.gnome.desktop.interface color-scheme 'prefer-dark'
  set_gsetting org.gnome.desktop.interface accent-color 'teal'

  # Respaldo para aplicaciones GTK3 / temas Yaru si existen en el sistema
  if [[ -d /usr/share/themes/Yaru-teal-dark ]]; then
    set_gsetting org.gnome.desktop.interface gtk-theme 'Yaru-teal-dark'
  elif [[ -d /usr/share/themes/Yaru-dark ]]; then
    set_gsetting org.gnome.desktop.interface gtk-theme 'Yaru-dark'
  fi

  if [[ -d /usr/share/icons/Yaru-teal ]]; then
    set_gsetting org.gnome.desktop.interface icon-theme 'Yaru-teal'
  fi

  info "Configurando el Dock abajo con tamaño de iconos ${DOCK_ICON_SIZE}..."
  set_gsetting org.gnome.shell.extensions.dash-to-dock dock-position 'BOTTOM'
  set_gsetting org.gnome.shell.extensions.dash-to-dock dash-max-icon-size "${DOCK_ICON_SIZE}"

  info "Configurando fondo de pantalla sólido color menta (${MINT_COLOR})..."
  set_gsetting org.gnome.desktop.background picture-uri ""
  set_gsetting org.gnome.desktop.background picture-uri-dark ""
  set_gsetting org.gnome.desktop.background picture-options 'none'
  set_gsetting org.gnome.desktop.background color-shading-type 'solid'
  set_gsetting org.gnome.desktop.background primary-color "${MINT_COLOR}"
}

configure_gnome

info "¡Configuración completada! Reinicia la sesión si algún ajuste visual no se refleja al instante."
