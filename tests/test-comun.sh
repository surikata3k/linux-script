#!/usr/bin/env bash
# shellcheck disable=SC2034,SC2154,SC2329  # las pruebas fijan variables y sustituyen comandos que usan los scripts cargados
# Pruebas del código común (src/comun.sh) a través de install.sh.
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
cargar install.sh

echo "-- Nombre del equipo"
cierto "nombre válido: pc-aula"     nombre_valido pc-aula
cierto "nombre válido: a"           nombre_valido a
falso  "nombre no válido: PC_Aula"  nombre_valido PC_Aula
falso  "nombre no válido: -pc"      nombre_valido -pc
falso  "nombre no válido: pc-"      nombre_valido pc-
falso  "nombre no válido: vacío"    nombre_valido ""

hostname() { echo "pc-aula"; }   # el nombre no cambia: solo se toca /etc/hosts
FICHERO_HOSTS="$TMP_PRUEBA/hosts"
printf '127.0.0.1\tlocalhost\n127.0.1.1\tviejo\n::1\tlocalhost ip6-localhost\n' > "$FICHERO_HOSTS"
NOMBRE_EQUIPO=pc-aula
configurar_nombre_equipo >/dev/null
configurar_nombre_equipo >/dev/null   # dos veces: no debe duplicar la línea
igual "/etc/hosts con nombre.home.arpa tras 127.0.0.1" "$(cat "$FICHERO_HOSTS")" \
  "$(printf '127.0.0.1\tlocalhost\n127.0.1.1\tpc-aula.home.arpa pc-aula\n::1\tlocalhost ip6-localhost')"

echo "-- Prompt de root"
FICHERO_BASHRC_ROOT="$TMP_PRUEBA/bashrc"
echo "# bashrc original" > "$FICHERO_BASHRC_ROOT"
prompt_root_rojo >/dev/null
prompt_root_rojo >/dev/null
igual "el bloque del prompt aparece una sola vez" \
  "$(grep -c '>>> linux-script: prompt root rojo >>>' "$FICHERO_BASHRC_ROOT")" 1
contiene "conserva el contenido original" "$(cat "$FICHERO_BASHRC_ROOT")" "# bashrc original"

echo "-- Copias de seguridad"
echo hola > "$TMP_PRUEBA/fichero"
copia_seguridad "$TMP_PRUEBA/fichero" >/dev/null
igual "copia fichero.bak-FECHA" "$(cat "$TMP_PRUEBA/fichero.bak-$SELLO")" hola
cierto "sin fichero no hace nada" copia_seguridad "$TMP_PRUEBA/no-existe"

echo "-- Menús"
cierto "nombre está marcado por defecto"     seleccionada nombre
falso  "reiniciar no está marcado"           seleccionada reiniciar
falso  "una opción que no existe no está marcada" seleccionada no-existe
marcar_opcion reiniciar 1
cierto "marcar_opcion marca"                 seleccionada reiniciar
marcar_opcion nombre 0
falso  "marcar_opcion desmarca"              seleccionada nombre

echo "-- apt"
igual "needrestart no pregunta" "$NEEDRESTART_MODE" a
igual "apt no interactivo" "$DEBIAN_FRONTEND" noninteractive

terminar
