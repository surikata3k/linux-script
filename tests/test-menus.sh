#!/usr/bin/env bash
# Prueba los menús interactivos de los dos scripts en una terminal simulada (script).
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
requiere script

# simular SCRIPT RESPUESTAS...: ejecuta menus-interno.sh en una terminal y le escribe
# las respuestas, una por línea; devuelve lo que se ha visto (sin colores ni \r)
simular() {
  local script="$1"; shift
  {
    sleep 1
    printf '%s\n' "$@"
    sleep 3
  } | script -qec "bash '$RAIZ/tests/menus-interno.sh' $script" /dev/null 2>&1 \
    | tr -d '\r' | sed 's/\x1b\[[0-9;]*m//g'
}

echo "-- ubuntu-desktop.sh"
# Nombre no válido y luego válido; desmarca curl (2) y Brave (10); desmarca el cortafuegos (3)
salida=$(simular ubuntu-desktop.sh "PC_Malo" "PC-Aula" "2 10" "" "3" "" "s")
contiene "rechaza un nombre no válido" "$salida" "Nombre no válido"
contiene "pregunta las aplicaciones"   "$salida" "¿Qué aplicaciones y paquetes quieres instalar?"
contiene "pregunta la configuración"   "$salida" "¿Qué cambios de configuración quieres aplicar?"
contiene "desmarca curl"               "$salida" "[ ] curl"
contiene "resumen: nombre en minúsculas" "$salida" "Nombre del equipo: pc-aula"
resumen=$(sed -n '/Se va a aplicar:/,$p' <<< "$salida")
no_contiene "resumen: sin curl"        "$resumen" " curl"
no_contiene "resumen: sin Brave"       "$resumen" "brave"
contiene    "resumen: con VS Code"     "$resumen" "vscode"
no_contiene "resumen: sin cortafuegos" "$resumen" "cortafuegos"
contiene "confirma"                    "$salida" "CONFIRMADO"

echo "-- ubuntu-desktop.sh: salir con q"
salida=$(simular ubuntu-desktop.sh "" "q")
contiene "sale sin hacer cambios" "$salida" "Saliendo sin hacer cambios"
no_contiene "no llega a confirmar" "$salida" "CONFIRMADO"

echo "-- install.sh"
# Desmarca la red (8), el DNS del DHCP (9) y el DNS (10); nombre; ningún usuario en sudo
salida=$(simular install.sh "8 9 10" "" "servidor1" "-" "s")
contiene "muestra el menú"            "$salida" "Cambios que puede hacer el script:"
contiene "desmarca la red"            "$salida" "[ ] Configurar las interfaces de red"
resumen=$(sed -n '/Se va a aplicar:/,$p' <<< "$salida")
contiene    "resumen: nombre"         "$resumen" "Nombre del equipo: servidor1"
contiene    "resumen: paquetes"       "$resumen" "Instalar: openssh-server curl sudo git"
no_contiene "resumen: sin DNS"        "$resumen" "DNS en"
contiene "confirma"                   "$salida" "CONFIRMADO"

terminar
