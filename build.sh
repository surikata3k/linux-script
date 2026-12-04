#!/usr/bin/env bash
#
# build.sh — Genera los scripts de la raíz (install.sh, ubuntu-desktop.sh) a partir de src/.
#
# Cada script de src/ tiene una línea "# @incluir comun.sh" que se sustituye por el código
# común de src/comun.sh. El resultado es un único fichero autónomo, para que se pueda seguir
# ejecutando con "wget -qO- .../script.sh | bash".
#
# Uso:
#   ./build.sh               genera los scripts
#   ./build.sh --comprobar   falla si algún script generado no está al día (lo usa la CI)
#
set -euo pipefail
cd "$(dirname "$0")"

comprobar=0
[ "${1:-}" = --comprobar ] && comprobar=1

generar() {   # generar src/script.sh -> escribe el script completo
  awk -v comun=src/comun.sh '
    NR == 1 {
      print
      print "#"
      print "# FICHERO GENERADO por build.sh a partir de " FILENAME " y src/comun.sh."
      print "# No lo edites aquí: edita src/ y ejecuta ./build.sh."
      next
    }
    /^# @incluir comun\.sh$/ {
      while ((getline linea < comun) > 0) print linea
      close(comun)
      next
    }
    { print }
  ' "$1"
}

estado=0
for src in src/*.sh; do
  [ "$src" = src/comun.sh ] && continue
  destino=$(basename "$src")
  if [ "$comprobar" = 1 ]; then
    if ! diff -q <(generar "$src") "$destino" >/dev/null 2>&1; then
      echo "$destino no está al día con $src: ejecuta ./build.sh"
      estado=1
    fi
  else
    generar "$src" > "$destino"
    chmod +x "$destino"
    echo "Generado $destino"
  fi
done
exit "$estado"
