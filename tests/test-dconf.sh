#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154,SC2329  # las pruebas fijan variables y sustituyen comandos que usan los scripts cargados
# Prueba los ajustes del escritorio de ubuntu-desktop.sh: los escribe en una base de datos
# de dconf temporal y los lee con gsettings como lo haría la sesión de Ubuntu, para
# comprobar que se aplican por encima de los valores por defecto de Ubuntu.
#
# Necesita: dconf, gsettings y los esquemas de GNOME Shell, el dock de Ubuntu, Ptyxis y
# gnome-terminal (o GSETTINGS_SCHEMA_DIR apuntando a una carpeta con ellos compilados).
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
requiere dconf gsettings

hay_esquema() {
  gsettings list-schemas 2>/dev/null | grep -qx "$1" \
    || gsettings list-relocatable-schemas 2>/dev/null | grep -qx "$1"
}
for esquema in org.gnome.desktop.interface org.gnome.desktop.background org.gnome.shell \
               org.gnome.shell.extensions.dash-to-dock org.gnome.Terminal.Legacy.Profile; do
  hay_esquema "$esquema" || omitir "falta el esquema $esquema"
done
# Ptyxis solo existe a partir de Ubuntu 25.04: si no está, se comprueba solo gnome-terminal
HAY_PTYXIS=0
hay_esquema org.gnome.Ptyxis && HAY_PTYXIS=1

cargar ubuntu-desktop.sh
DIR_DCONF="$TMP_PRUEBA/dconf"
DIR_TEMAS="$TMP_PRUEBA/themes"; DIR_ICONOS="$TMP_PRUEBA/icons"
mkdir -p "$DIR_TEMAS/Yaru-prussiangreen-dark" "$DIR_ICONOS/Yaru-prussiangreen"
DIR_APLICACIONES="$TMP_PRUEBA/apps"; DIR_APLICACIONES_SNAP="$TMP_PRUEBA/snap"
mkdir -p "$DIR_APLICACIONES" "$DIR_APLICACIONES_SNAP"
touch "$DIR_APLICACIONES/"{org.gnome.Ptyxis.desktop,code.desktop,brave-browser.desktop}
export XDG_CURRENT_DESKTOP=ubuntu:GNOME

# Sin sesión gráfica; "dconf update" compila la base de datos temporal
sesion_usuario_activa() { return 1; }
dconf() {
  if [ "$1" = update ]; then command dconf compile "$DIR_DCONF/db/local" "$DIR_DCONF/db/local.d"
  else command dconf "$@"; fi
}

configurar_gnome    >/dev/null
configurar_dock     >/dev/null
configurar_terminal >/dev/null
cierto "dconf compila la base de datos" test -f "$DIR_DCONF/db/local"
contiene "activa la base de datos de sistema" "$(cat "$DIR_DCONF/profile/user")" "system-db:local"

# Se leen los valores como la sesión "ubuntu", con la base de datos de sistema temporal
printf 'user-db:linux-script-pruebas\nfile-db:%s\n' "$DIR_DCONF/db/local" > "$TMP_PRUEBA/perfil"
leer() { DCONF_PROFILE="$TMP_PRUEBA/perfil" GSETTINGS_BACKEND=dconf command gsettings get "$@" 2>/dev/null; }

echo "-- GNOME"
igual "tema oscuro"         "$(leer org.gnome.desktop.interface color-scheme)" "'prefer-dark'"
# accent-color existe a partir de GNOME 47 (Ubuntu 24.10); en 24.04 el acento lo da el tema Yaru
if gsettings list-keys org.gnome.desktop.interface 2>/dev/null | grep -qx accent-color; then
  igual "acento teal"       "$(leer org.gnome.desktop.interface accent-color)" "'teal'"
else
  echo "  (sin la clave accent-color en este GNOME: el acento lo da el tema Yaru)"
fi
igual "tema GTK3"           "$(leer org.gnome.desktop.interface gtk-theme)" "'Yaru-prussiangreen-dark'"
igual "iconos"              "$(leer org.gnome.desktop.interface icon-theme)" "'Yaru-prussiangreen'"
igual "% de batería"        "$(leer org.gnome.desktop.interface show-battery-percentage)" "true"
igual "fondo sin imagen"    "$(leer org.gnome.desktop.background picture-options)" "'none'"
igual "fondo sólido"        "$(leer org.gnome.desktop.background color-shading-type)" "'solid'"
igual "fondo menta"         "$(leer org.gnome.desktop.background primary-color)" "'#98D8C8'"

echo "-- Dock"
igual "dock abajo"          "$(leer org.gnome.shell.extensions.dash-to-dock dock-position)" "'BOTTOM'"
igual "iconos de 26 px"     "$(leer org.gnome.shell.extensions.dash-to-dock dash-max-icon-size)" "26"
igual "botón a la izquierda" "$(leer org.gnome.shell.extensions.dash-to-dock show-apps-at-top)" "true"
igual "clic minimiza"       "$(leer org.gnome.shell.extensions.dash-to-dock click-action)" "'minimize'"
favoritos=$(leer org.gnome.shell favorite-apps)
contiene    "fija la terminal"    "$favoritos" "'org.gnome.Ptyxis.desktop'"
contiene    "fija VS Code"        "$favoritos" "'code.desktop'"
contiene    "fija Brave"          "$favoritos" "'brave-browser.desktop'"
no_contiene "quita Firefox"       "$favoritos" "firefox"
no_contiene "quita App Center"    "$favoritos" "snap-store"
no_contiene "quita Ayuda"         "$favoritos" "Yelp"

echo "-- Terminal"
p="org.gnome.Ptyxis.Profile:/org/gnome/Ptyxis/Profiles/$PTYXIS_PERFIL/"
t="org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:$GTERM_PERFIL/"
fuente="'$(fuente_terminal)'"
if [ "$HAY_PTYXIS" = 1 ]; then
  igual "Ptyxis: perfil por defecto" "$(leer org.gnome.Ptyxis default-profile-uuid)" "'$PTYXIS_PERFIL'"
  igual "Ptyxis: paleta Dracula"     "$(leer "$p" palette)" "'dracula'"
  igual "Ptyxis: fuente propia"      "$(leer org.gnome.Ptyxis use-system-font)" "false"
  igual "Ptyxis: fuente de 12"       "$(leer org.gnome.Ptyxis font-name)" "$fuente"
else
  echo "  (sin Ptyxis en este sistema: solo se comprueba gnome-terminal)"
fi
igual "gnome-terminal: colores Dracula" "$(leer "$t" background-color)" "'#282A36'"
igual "gnome-terminal: paleta Dracula"  "$(leer "$t" palette)" "$DRACULA_PALETA"
igual "gnome-terminal: fuente de 12"    "$(leer "$t" font)" "$fuente"
contiene "la fuente es de tamaño 12" "$fuente" " 12'"

terminar
