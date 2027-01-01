#!/bin/bash
# Desde la raíz de la compilación, tras ./configure y make release.
set -eu
a=$(cd "$(dirname "$0")" && pwd)
if ! test -x bin/superterm || ! test -f test/stlib.py; then
    echo 'Se requiere una copia de SuperTerm compilada en el directorio actual.' >&2
    exit 1
fi
temp=$(mktemp -d)
trap 'rm -rf -- "$temp"' EXIT
export HOME=$temp/home SUPERTERM_TEST_HOME_BASE=$temp/t
export PYTHONDONTWRITEBYTECODE=1
mkdir "$HOME" "$temp/u"
for prueba in numeros guardar pantalla bloques; do
    fpc -Mobjfpc -Sh -O4 -gl -Fusrc -Fuvendor/fv322 -FU"$temp/u" -FE"$temp" "$a/$prueba.pas" > "$temp/compilacion" || {
        cat "$temp/compilacion"
        exit 1
    }
    echo "---- $prueba"
    if [[ $prueba == guardar ]] && command -v strace > /dev/null; then
        TMPDIR="$temp" strace -e trace=open,openat -o "$temp/archivos" "$temp/guardar"
        echo "Aperturas con truncado del temporal de sesión"
        grep -c 'stg.*O_TRUNC' "$temp/archivos" || true
    else
        TMPDIR="$temp" "$temp/$prueba" "${1:-}"
    fi
done
for prueba in casos visores salida historial etiqueta; do
    echo "---- $prueba"
    python3 "$a/$prueba.py"
done
bash "$a/instalacion.sh"
