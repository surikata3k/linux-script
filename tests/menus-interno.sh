#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154,SC2329  # las pruebas fijan variables y sustituyen comandos que usan los scripts cargados
# Lo usa test-menus.sh dentro de una terminal simulada: hace las mismas preguntas que el
# script indicado ($1) y escribe "CONFIRMADO" si se confirma, sin cambiar nada del sistema.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
cargar "$1"
USUARIO_ESCRITORIO=alumno

case "$1" in
  ubuntu-desktop.sh)
    preguntar_nombre_equipo
    elegir_opciones "¿Qué aplicaciones y paquetes quieres instalar?" APLICACIONES SEL_APLICACIONES
    elegir_opciones "¿Qué cambios de configuración quieres aplicar?" TAREAS SEL_TAREAS
    for t in "${APLICACIONES[@]}"; do
      [[ "$t" == pkg:* ]] && seleccionada "$t" && PAQUETES+=("${t#pkg:}")
    done
    ;;
  install.sh)
    primer_usuario_home() { echo alumno; }
    getent() { [ "$2" = alumno ]; }
    elegir_opciones "Cambios que puede hacer el script:" TAREAS SELECCION
    for t in "${TAREAS[@]}"; do
      [[ "$t" == pkg:* ]] && seleccionada "$t" && PAQUETES+=("${t#pkg:}")
    done
    preguntar_nombre_equipo
    preguntar_usuario_sudo
    ;;
esac
confirmar
echo "CONFIRMADO"
