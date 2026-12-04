#!/usr/bin/env bash
#
# tests/run.sh — Ejecuta todas las pruebas (tests/test-*.sh).
#
# Una prueba que necesita algo que no está instalado (dconf, esquemas de GNOME, red...)
# se omite. Con TESTS_ESTRICTOS=1 (en la CI) una prueba omitida cuenta como fallo.
#
cd "$(dirname "$0")" || exit 1

fallos=0
omitidas=0
for prueba in test-*.sh; do
  echo "=== $prueba"
  bash "$prueba"
  case $? in
    0)  ;;
    77) omitidas=$((omitidas + 1)) ;;
    *)  fallos=$((fallos + 1)) ;;
  esac
done

echo
echo "Pruebas con fallos: $fallos. Omitidas: $omitidas."
if [ "$fallos" -gt 0 ]; then exit 1; fi
if [ "$omitidas" -gt 0 ] && [ "${TESTS_ESTRICTOS:-0}" = 1 ]; then
  echo "TESTS_ESTRICTOS=1: no se permite omitir pruebas."
  exit 1
fi
exit 0
