# shellcheck shell=bash
# tests/lib.sh — Funciones comunes de las pruebas.

RAIZ=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
FALLOS=0
TMP_PRUEBA=$(mktemp -d)
trap 'rm -rf "$TMP_PRUEBA"' EXIT

# cargar SCRIPT: carga las funciones de un script de la raíz sin ejecutar su main()
cargar() {
  export LINUX_SCRIPT_TEST=1
  # shellcheck source=/dev/null
  source "$RAIZ/$1"
  set +euE +o pipefail
  trap - ERR
}

igual() {   # igual DESCRIPCIÓN OBTENIDO ESPERADO
  if [ "$2" = "$3" ]; then
    echo "  ok    $1"
  else
    echo "  FALLO $1"
    echo "        esperado: [$3]"
    echo "        obtenido: [$2]"
    FALLOS=$((FALLOS + 1))
  fi
}

cierto() {   # cierto DESCRIPCIÓN COMANDO...: el comando debe acabar bien
  local d="$1"; shift
  if "$@"; then echo "  ok    $d"; else echo "  FALLO $d"; FALLOS=$((FALLOS + 1)); fi
}

falso() {   # falso DESCRIPCIÓN COMANDO...: el comando debe fallar
  local d="$1"; shift
  if "$@"; then echo "  FALLO $d"; FALLOS=$((FALLOS + 1)); else echo "  ok    $d"; fi
}

contiene() {   # contiene DESCRIPCIÓN TEXTO SUBCADENA
  case "$2" in
    *"$3"*) echo "  ok    $1" ;;
    *)      echo "  FALLO $1: no contiene [$3]"; FALLOS=$((FALLOS + 1)) ;;
  esac
}

no_contiene() {   # no_contiene DESCRIPCIÓN TEXTO SUBCADENA
  case "$2" in
    *"$3"*) echo "  FALLO $1: contiene [$3]"; FALLOS=$((FALLOS + 1)) ;;
    *)      echo "  ok    $1" ;;
  esac
}

requiere() {   # requiere COMANDO...: si falta alguno, la prueba se omite
  local c
  for c in "$@"; do
    command -v "$c" >/dev/null 2>&1 || omitir "falta el comando '$c'"
  done
}

omitir() {
  echo "  OMITIDA: $*"
  exit 77
}

terminar() {
  if [ "$FALLOS" -eq 0 ]; then
    echo "  Todo correcto"
    exit 0
  fi
  echo "  $FALLOS comprobaciones fallidas"
  exit 1
}
